// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! All the sessions section's I/O around the pure engine
//! (ClaudeSessionService.swift; spec 02-sessions §1, §2.4, §2.8, §6): it
//! scans Claude Code's registry, tails transcripts, takes hook messages
//! from the pipe, holds permission hooks until the person answers, types
//! replies through the session's host, and publishes snapshots to the island.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use tauri::{AppHandle, Emitter, Manager, Wry};

use super::agent_colors::AgentColors;
use super::background;
use super::codex::client::CodexClient;
use super::codex::state::Answer as CodexAnswer;
use super::containers;
use super::engine::Engine;
use super::file_diff::FileDiff;
use super::finish;
use super::hook_agents::{self, Tracker as HookAgents};
use super::hook_message::{self, Decision, HookMessage};
use super::inspection::Origin;
use super::models::{
    self, ChatMessage, ContentPolicy, HookEvent, HostKind, Session, SessionCounts, SessionEvent,
    SessionRecord, Time,
};
use super::plan_modes::PlanMode;
use super::registry::{self, RegistryFile};
use super::remote;
use super::sample;
use super::transcript::{self, NoPricing, TranscriptReader};
use crate::hooks::{self, transport::HookConnection};
use crate::hosts::{self, Located};

/// Ticks while anything is going on, and when all is quiet.
const ACTIVE_TICK: Duration = Duration::from_secs(1);
const QUIET_TICK: Duration = Duration::from_secs(3);
/// A permission hook is let go a little before Claude Code's 600 s timeout.
/// How long a Kiro CLI turn is quiet before its log is read for an end (#238).
const KIRO_QUIET: Time = 3.0;
const HOOK_PATIENCE: f64 = 590.0;
/// A line longer than this is not one worth reading.
const MAX_LINE: usize = 32 * 1024 * 1024;
const CHUNK: usize = 4 * 1024 * 1024;

#[cfg(not(any(windows, target_os = "linux")))]
const PID_DOMAINS: &[&str] = registry::MAC_PID_DOMAINS;

/// The `pidDomain`s of records written on this machine.
fn pid_domains() -> &'static [&'static str] {
    #[cfg(target_os = "linux")]
    return crate::linux::sessions::pid_domains();
    #[cfg(windows)]
    return windows_pid_domains();
    #[cfg(not(any(windows, target_os = "linux")))]
    PID_DOMAINS
}

/// "win32" and "win32:<this machine's host name>", the name Node's
/// `os.hostname()` gives (GetComputerNameExW's DNS host name).
#[cfg(windows)]
fn windows_pid_domains() -> &'static [&'static str] {
    static DOMAINS: std::sync::OnceLock<Vec<&'static str>> = std::sync::OnceLock::new();
    DOMAINS.get_or_init(|| {
        let host = unsafe {
            use windows::Win32::System::SystemInformation::{
                ComputerNameDnsHostname, GetComputerNameExW,
            };
            let mut size = 0u32;
            let _ = GetComputerNameExW(ComputerNameDnsHostname, None, &mut size);
            let mut buffer = vec![0u16; size as usize + 1];
            GetComputerNameExW(
                ComputerNameDnsHostname,
                Some(windows::core::PWSTR(buffer.as_mut_ptr())),
                &mut size,
            )
            .ok()
            .map(|_| String::from_utf16_lossy(&buffer[..size as usize]))
        };
        registry::windows_pid_domains(host.as_deref())
            .into_iter()
            .map(|domain| &*Box::leak(domain.into_boxed_str()))
            .collect()
    })
}

/// How often Agent View is asked: more often while it has sessions.
const JOBS_EVERY: Time = 10.0;
const JOBS_EVERY_QUIETLY: Time = 60.0;
/// How long a session's checkout is trusted before HEAD is read again (#233).
const HEAD_FRESH: Time = 3.0;

pub fn now() -> Time {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

/// What the island receives (windows/src/sessions/types.ts `Snapshot`).
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Published<'a> {
    sessions: &'a [Session],
    counts: SessionCounts,
    previews: bool,
    /// Claude Code is installed, so the island can start sessions in a terminal.
    can_start: bool,
    /// Its Agent View is on, so it can run them in the background too.
    background_available: bool,
    /// Codex is installed, so New session can start it too.
    can_start_codex: bool,
    /// Gemini CLI, Copilot CLI, OpenCode and `cursor-agent` found on this PC.
    startable_agents: Vec<&'static str>,
    hooks_installed: bool,
    /// The agent teams sessions lead, by session id (#311).
    #[serde(skip_serializing_if = "HashMap::is_empty")]
    teams: HashMap<String, super::teams::Team>,
    /// Sessions to start later, in the order they were made (#512).
    #[serde(skip_serializing_if = "<[_]>::is_empty")]
    scheduled: &'a [super::scheduled::ScheduledStart],
    /// Prompts queued for when a turn ends, and those left unsent (#512).
    #[serde(skip_serializing_if = "<[_]>::is_empty")]
    queued: &'a [super::scheduled::QueuedPrompt],
}

/// A hook session that is a teammate in a pane of its own (#311).
#[derive(Clone, Debug)]
struct PaneLink {
    lead: String,
    name: String,
    /// Its `claude` process, which Open and Reply reach.
    pid: u32,
    transcript: Option<PathBuf>,
}

/// The pane teammate a hook comes from, by the `claude` process that ran
/// it: started with `--parent-session-id` and `--agent-name`. Looked up once
/// per hook session.
fn pane_link(inner: &mut Inner, session: &str, peer: Option<u32>) -> Option<PaneLink> {
    if let Some(known) = inner.pane_links.get(session) {
        return known.clone();
    }
    let found = peer
        .and_then(hosts::process::ancestors)
        .into_iter()
        .flatten()
        .find_map(|entry| {
            let line = hosts::process::metadata(entry.pid)?.command_line;
            let args: Vec<&str> = line.split_whitespace().collect();
            let pane = super::teams::pane_args(&args)?;
            Some(PaneLink {
                lead: pane.lead_session,
                name: pane.name,
                pid: entry.pid,
                transcript: None,
            })
        });
    // Only a hook session with no record of its own gets here; most are a
    // session whose record is not read yet, so a miss is kept until the next tick.
    if found.is_some() || inner.pane_links.len() < 256 {
        inner.pane_links.insert(session.to_owned(), found.clone());
    }
    found
}

/// A permission hook waiting on the person's answer.
struct Pending {
    connection: HookConnection,
    session: String,
    suggestions: Option<Value>,
    question_input: Option<Map<String, Value>>,
    approval_input: Option<Map<String, Value>>,
    plan_modes: Vec<PlanMode>,
    since: Time,
}

/// Reads what was appended to a file since the last time.
struct Tail {
    offset: u64,
    partial: Vec<u8>,
    /// The file's first bytes, to notice it was rewritten in place.
    head: Vec<u8>,
    reader: TranscriptReader,
}

impl Tail {
    fn new(policy: ContentPolicy, path: &Path) -> Self {
        Tail {
            offset: 0,
            partial: Vec::new(),
            head: Vec::new(),
            reader: TranscriptReader::new(policy, &path.to_string_lossy()),
        }
    }

    /// Complete new lines; starts over when the file shrank or was rewritten.
    fn lines(&mut self, path: &Path, policy: ContentPolicy) -> Vec<Vec<u8>> {
        let Ok(mut file) = File::open(path) else {
            return Vec::new();
        };
        let Ok(meta) = file.metadata() else {
            return Vec::new();
        };
        let len = meta.len();
        let mut head = vec![0u8; len.min(4096) as usize];
        let _ = file.read_exact(&mut head);
        let rewritten = !self.head.is_empty()
            && !head.starts_with(&self.head[..self.head.len().min(head.len())]);
        if len < self.offset || rewritten {
            *self = Tail::new(policy, path);
        }
        self.head = head;
        if len == self.offset || file.seek(SeekFrom::Start(self.offset)).is_err() {
            return Vec::new();
        }
        let mut buf = vec![0u8; ((len - self.offset) as usize).min(CHUNK)];
        let Ok(read) = file.read(&mut buf) else {
            return Vec::new();
        };
        buf.truncate(read);
        self.offset += read as u64;
        self.partial.extend_from_slice(&buf);
        let mut lines = Vec::new();
        while let Some(end) = self.partial.iter().position(|&b| b == b'\n') {
            let line: Vec<u8> = self.partial.drain(..=end).collect();
            if line.len() <= MAX_LINE {
                lines.push(line);
            }
        }
        if self.partial.len() > MAX_LINE {
            self.partial.clear();
        }
        lines
    }
}

/// An OpenCode permission request whose plugin waits for the island's answer.
struct AgentPending {
    connection: HookConnection,
    session: String,
    since: Time,
    /// The input of a ZCode or Qoder question, handed back with the answers.
    input: Option<serde_json::Map<String, serde_json::Value>>,
    /// The rules a Qoder request suggests, which Always adds (#318).
    suggestions: Option<serde_json::Value>,
}

struct Inner {
    /// The config folder each local Claude session's record lives in, by
    /// session id, and the accounts on this PC (#216).
    session_homes: HashMap<String, String>,
    /// Claude Code's model catalog of each config folder in use, and when it
    /// was last read, for each model's context window (#308).
    context_catalogs: HashMap<String, (Time, Option<background::ClaudeCatalog>)>,
    accounts: Vec<super::accounts::Account>,
    #[cfg(any(windows, target_os = "linux"))]
    local_codex: Vec<super::codex::local::LocalSession>,
    /// Gemini CLI's, Copilot CLI's, OpenCode's and Cursor's sessions.
    hook_agents: HookAgents,
    /// Prompts the phone sent to Claude Code sessions, for their prompt
    /// hooks to tell them so (#497).
    phone_origins: super::phone_hint::PhoneOrigins,
    /// Where each Hermes session runs: its hooks name only its gateway (#244).
    hermes_places: super::hermes::Places,
    /// Which of Qwen Code's events end or carry on its turns (#239).
    qwen_turns: super::qwen::Turns,
    /// Each CodeBuddy session's transcript, as its hooks name it (#319).
    codebuddy_transcripts: HashMap<String, String>,
    /// The question or plan review each MiniMax session waits on, by
    /// MiniMax's id, and the data folder its hooks came from (#320).
    minimax_waits: HashMap<String, (String, PathBuf)>,
    /// Each Gemini CLI or Copilot CLI dialog the island shows a card for:
    /// its request, the log that tells when it was answered in the agent,
    /// when it was asked, and Copilot's own id for it (#417).
    terminal_asks: HashMap<String, TerminalAsk>,
    /// Gemini CLI and Copilot CLI requests whose keys are being pressed, so a
    /// second click can't press them again (#417).
    pressing: HashSet<String>,
    /// Requests an approval rule answers that weren't answered as they came:
    /// an agent answered with keys, or a card shown before the rule was made
    /// (#513). Hidden while their answer goes; one whose answer didn't go
    /// shows its card again.
    ruled: HashMap<String, RuledAsk>,
    /// Their answers, sent once the lock is let go: (session, request, rule).
    rule_queue: Vec<(String, models::Permission, OwnAnswer)>,
    /// The Gemini CLI release each agent process runs, once read (#417).
    gemini_versions: HashMap<i32, Option<String>>,
    /// Cline's sessions, read from its own store (#241).
    cline: super::cline::Watcher,
    /// When Cline's store last changed, so it is read again only then.
    cline_stamp: Vec<Option<std::time::SystemTime>>,
    /// The CLI that shows each session Cline's hub runs, as the hub last said.
    cline_shown: Arc<Mutex<HashMap<String, i32>>>,
    cline_asking: Arc<std::sync::atomic::AtomicBool>,
    /// Goose's sessions, read from its own store (#313).
    goose: super::goose::Watcher,
    /// When Goose's store last changed, so it is read again only then.
    goose_stamp: Vec<Option<std::time::SystemTime>>,
    /// Aider's sessions, read from its processes, terminals and chat histories (#314).
    aider: super::aider::Watcher,
    agent_pending: HashMap<String, AgentPending>,
    /// Sessions whose turn the person stopped from the island, and when (#309).
    stopped: HashMap<String, Time>,
    /// Continue after the limit resets (#511).
    resumer: super::limit_resume::Resumer,
    /// Sessions to start later and prompts queued for a turn's end (#512).
    schedule: super::scheduled::Schedule,
    /// What stops each setup command running now, by its start's id (#639).
    setups: HashMap<String, Arc<AtomicBool>>,
    inspection: super::inspection::Gate,
    /// What each ask looks like it does, for the queue's Allow all (#269).
    risks: super::risk::Cache,
    /// Each OpenCode's plugin listening for replies, by its process.
    listeners: HashMap<i32, HookConnection>,
    /// The Mistral Vibe sessions a New session runs through the island's
    /// app-server proxy, by the proxy's process. Those approvals and
    /// questions are answered here; Vibe's hooks only hear of them, so
    /// theirs are dropped.
    proxied: HashMap<String, u32>,
    /// The agents whose sessions the list shows.
    hidden_agents: HashSet<models::Provider>,
    /// The Claude app's switches: its Code tab's sessions shown, Cowork's
    /// files read, and what Cowork last listed (#246).
    claude_desktop_shown: bool,
    /// Sessions the person muted or hid one by one (#310).
    quiet_marks: super::quiet::Marks,
    cowork_read: bool,
    cowork: super::claude_desktop::Cowork,
    cowork_rows: Vec<models::Session>,
    cowork_events: Vec<models::SessionEvent>,
    branches: HashMap<String, (Option<String>, Time)>,
    /// Each local session's checkout, read again every few seconds (#233).
    heads: HashMap<String, (hook_agents::Head, Time)>,
    engine: Engine,
    agent_colors: AgentColors,
    tails: HashMap<PathBuf, Tail>,
    /// Where each session's transcript is, as the hooks said or a scan found.
    transcripts: HashMap<String, PathBuf>,
    hosts: HashMap<i32, Located>,
    /// OpenClaw's terminal UI and where it runs, looked for every few
    /// seconds while its gateway reports (#316).
    openclaw_terminal: (Time, Option<Located>),
    last_records: HashMap<i32, SessionRecord>,
    pending: HashMap<String, Pending>,
    metas_read: HashSet<PathBuf>,
    task_stamps: HashMap<String, SystemTime>,
    /// Each lead's team config file as last read: none once it is gone (#311).
    team_stamps: HashMap<String, Option<SystemTime>>,
    /// Hook sessions that are teammates in panes of their own, by their
    /// process; None for a session that is not one (#311).
    pane_links: HashMap<String, Option<PaneLink>>,
    sessions: Vec<Session>,
    ticks: u64,
    hooks_installed: bool,
    /// What Agent View last listed, and when each ended job ended.
    background_jobs: Vec<background::Job>,
    background_endings: HashMap<String, Time>,
    background_branches: HashMap<String, String>,
    listing_jobs: bool,
    jobs_listed: Option<Time>,
    can_start: bool,
    can_start_codex: bool,
    startable_agents: Vec<&'static str>,
    background_available: bool,
    remote: RemoteHosts,
    /// The sample request onboarding shows (#168), which no agent asked, and
    /// what it has to tell the island next.
    sample: Option<Session>,
    sample_events: Vec<SessionEvent>,
    sample_round: u64,
}

/// The SSH hosts the person listed (sessions::remote), and what each last
/// showed.
#[derive(Default)]
struct RemoteHosts {
    links: HashMap<String, Arc<remote::Link>>,
    snapshots: HashMap<String, remote::Snapshot>,
    /// Remote transcripts being read, by alias and path on the host.
    tails: HashMap<(String, String), (remote::Tail, TranscriptReader)>,
    busy: HashSet<String>,
    failures: HashMap<String, String>,
    /// The loopback port forwarded hooks arrive on (Windows).
    bridge: Option<u16>,
}

impl RemoteHosts {
    fn is_peer(&self, pid: Option<u32>) -> bool {
        self.of_peer(pid).is_some()
    }

    /// The host whose link's process `pid` is.
    fn of_peer(&self, pid: Option<u32>) -> Option<&str> {
        let pid = pid?;
        let of = |l: &&Arc<remote::Link>| l.peer() == Some(pid);
        self.links.values().find(of).map(|l| l.alias.as_str())
    }
}

pub struct Service {
    app: AppHandle<Wry>,
    inner: Mutex<Inner>,
    codex: Mutex<Option<Arc<CodexClient>>>,
    /// Each remote host's Codex, by alias (issue #200).
    remote_codex: Mutex<HashMap<String, Arc<CodexClient>>>,
    /// Wakes the ticker for an early publish (Codex says something changed).
    wake: Mutex<Option<std::sync::mpsc::Sender<()>>>,
    /// One turn at a time at each session's keyboard: a stop, from its
    /// Escape to the prompt it clears, then a reply (#309).
    keyboards: Mutex<HashMap<String, Arc<Mutex<()>>>>,
    /// The session each page has open, by webview: only theirs send their
    /// conversation with the snapshots (`hold_chats`).
    chat_pages: Mutex<HashMap<String, String>>,
}

/// The most of a reply that reaches a session, from the island or the
/// phone: typed words and a voice note's alike (#214, #497).
pub(crate) const REPLY_LIMIT: usize = 4000;

/// A reply as it reaches a session: trimmed, and its first REPLY_LIMIT
/// characters.
pub(crate) fn reply_text(text: &str) -> String {
    text.trim().chars().take(REPLY_LIMIT).collect()
}

impl Service {
    pub fn start(app: AppHandle<Wry>) -> Arc<Self> {
        // What Allow all let through is kept beside the app's settings (#281).
        if let Ok(dir) = app.path().app_config_dir() {
            super::batch_log::LOG.set_path(dir.join("sessions").join("batch-approvals.json"));
        }
        // Merged worktrees the person kept, and who hears of a finished step (#618).
        if let Ok(dir) = app.path().app_config_dir() {
            finish::load_kept(dir.join("sessions").join("finish-kept.json"));
        }
        let telling = app.clone();
        finish::on_action(move || {
            let _ = telling.emit("sessions://finish", ());
            crate::phone::finish_changed();
        });
        // Starts and prompts waiting for later outlive a restart (#512).
        let schedule = app
            .path()
            .app_config_dir()
            .map(|dir| {
                super::scheduled::Schedule::load(dir.join("sessions").join(super::scheduled::FILE))
            })
            .unwrap_or_default();
        let service = Arc::new(Service {
            app,
            inner: Mutex::new(Inner {
                session_homes: HashMap::new(),
                context_catalogs: HashMap::new(),
                accounts: Vec::new(),
                #[cfg(any(windows, target_os = "linux"))]
                local_codex: Vec::new(),
                hook_agents: HookAgents::default(),
                phone_origins: Default::default(),
                hermes_places: Default::default(),
                cline: Default::default(),
                cline_stamp: Vec::new(),
                goose: Default::default(),
                goose_stamp: Vec::new(),
                cline_shown: Default::default(),
                cline_asking: Default::default(),
                aider: Default::default(),
                qwen_turns: Default::default(),
                codebuddy_transcripts: HashMap::new(),
                minimax_waits: HashMap::new(),
                agent_pending: HashMap::new(),
                stopped: HashMap::new(),
                resumer: Default::default(),
                schedule,
                setups: HashMap::new(),
                inspection: Default::default(),
                risks: {
                    let home = hooks::installer::home_dir()
                        .map(|h| h.to_string_lossy().into_owned())
                        .unwrap_or_default();
                    let managed = super::plan_modes::managed_settings();
                    let reader_home = home.clone();
                    super::risk::Cache::new(
                        &home,
                        Box::new(move |config, cwd| {
                            super::risk::Rules::read(config, Some(cwd), &managed, &reader_home)
                        }),
                    )
                },
                listeners: HashMap::new(),
                proxied: HashMap::new(),
                hidden_agents: HashSet::new(),
                claude_desktop_shown: true,
                quiet_marks: Default::default(),
                cowork_read: false,
                cowork: Default::default(),
                cowork_rows: Vec::new(),
                cowork_events: Vec::new(),
                branches: HashMap::new(),
                heads: HashMap::new(),
                engine: Engine::new(ContentPolicy::default()),
                agent_colors: AgentColors::default(),
                tails: HashMap::new(),
                transcripts: HashMap::new(),
                hosts: HashMap::new(),
                openclaw_terminal: (0.0, None),
                last_records: HashMap::new(),
                pending: HashMap::new(),
                metas_read: HashSet::new(),
                task_stamps: HashMap::new(),
                team_stamps: HashMap::new(),
                pane_links: HashMap::new(),
                sessions: Vec::new(),
                ticks: 0,
                terminal_asks: HashMap::new(),
                pressing: HashSet::new(),
                ruled: HashMap::new(),
                rule_queue: Vec::new(),
                gemini_versions: HashMap::new(),
                hooks_installed: false,
                background_jobs: Vec::new(),
                background_endings: HashMap::new(),
                background_branches: HashMap::new(),
                listing_jobs: false,
                jobs_listed: None,
                can_start: false,
                can_start_codex: false,
                startable_agents: Vec::new(),
                background_available: false,
                remote: RemoteHosts::default(),
                sample: None,
                sample_events: Vec::new(),
                sample_round: 0,
            }),
            codex: Mutex::new(None),
            remote_codex: Mutex::new(HashMap::new()),
            wake: Mutex::new(None),
            keyboards: Mutex::new(HashMap::new()),
            chat_pages: Mutex::new(HashMap::new()),
        });
        let (wake_tx, wake_rx) = std::sync::mpsc::channel::<()>();
        *service.wake.lock().unwrap() = Some(wake_tx.clone());
        let codex = CodexClient::start(move || {
            let _ = wake_tx.send(());
        });
        *service.codex.lock().unwrap() = Some(codex);
        hooks::page_service::set_app(service.app.clone());
        let hook_side = service.clone();
        if let Err(e) = hooks::transport::serve(hooks::APP_ID, move |connection| {
            hook_side.on_hook(connection)
        }) {
            eprintln!("openbar: Claude Code hooks unavailable: {e}");
        } else {
            crate::diagnostics::log::info("sessions", "listening for hooks");
        }
        let ticker = service.clone();
        thread::Builder::new()
            .name("claude-sessions".into())
            .spawn(move || {
                let mut next = std::time::Instant::now();
                loop {
                    let wait = next.saturating_duration_since(std::time::Instant::now());
                    match wake_rx.recv_timeout(wait) {
                        // Codex changed something: publish now, scan files on schedule.
                        Ok(()) => {
                            while wake_rx.try_recv().is_ok() {}
                            let mut inner = ticker.inner.lock().unwrap();
                            let t = now();
                            // A held request whose time is up goes back to its agent (#320).
                            ticker.release_agents(&mut inner, t);
                            ticker.publish(&mut inner, t);
                            drop(inner);
                            ticker.run_rules();
                        }
                        Err(_) => {
                            let busy = ticker.tick();
                            ticker.run_rules();
                            Service::list_background_jobs(&ticker, false);
                            // Hooks lost at launch or since come back (#236).
                            hooks::page_service::tick();
                            next = std::time::Instant::now()
                                + if busy { ACTIVE_TICK } else { QUIET_TICK };
                        }
                    }
                }
            })
            .expect("sessions thread");
        service
    }

    // MARK: Ticks

    /// One scan; true while any session works or waits, so the next comes sooner.
    fn tick(&self) -> bool {
        #[cfg(any(windows, target_os = "linux"))]
        let local_codex = super::codex::local::discover();
        let home = hooks::installer::home_dir();
        let by_home = home
            .as_deref()
            .map(registry_files_by_home)
            .unwrap_or_default();
        let per_home = records_by_home(&by_home);
        note_account_folder(&per_home, home.as_deref());
        let home_of: HashMap<i32, String> = per_home
            .iter()
            .flat_map(|(folder, records)| {
                records
                    .iter()
                    .map(move |r| (r.pid, folder.to_string_lossy().into_owned()))
            })
            .collect();
        let accounts = home
            .as_deref()
            .map(|home| {
                let found: Vec<PathBuf> =
                    by_home.iter().map(|(folder, _)| folder.clone()).collect();
                super::accounts::all(&found, &super::accounts::settings(), home)
            })
            .unwrap_or_default();
        let files: Vec<RegistryFile> = by_home.into_iter().flat_map(|(_, files)| files).collect();
        let scan = registry::scan(&files, pid_domains(), process_start);
        let mut inner = self.inner.lock().unwrap();
        #[cfg(any(windows, target_os = "linux"))]
        {
            inner.local_codex = local_codex;
        }
        inner.ticks += 1;
        let t = now();

        // A record being rewritten keeps its last good version for this tick.
        let mut records = scan.records;
        for pid in scan.unreadable {
            if let Some(last) = inner.last_records.get(&pid).cloned() {
                records.push(last);
            }
        }
        self.release_agents(&mut inner, t);
        let mut live: HashSet<i32> = records.iter().map(|r| r.pid).collect();
        live.extend(inner.hook_agents.pids());
        inner.hosts.retain(|pid, _| live.contains(pid));
        for record in &mut records {
            // A background session has no terminal to find.
            if record.job.is_some() {
                record.host = HostKind::Background;
                record.accepts_replies = true;
                continue;
            }
            // The Claude app's Code tab runs it: the app shows it, and has no
            // terminal to type a reply into (#246).
            if super::claude_desktop::is_code_tab(record.entrypoint.as_deref()) {
                record.host = HostKind::App;
                record.accepts_replies = false;
                record.host_name = Some(super::claude_desktop::NAME.to_owned());
                continue;
            }
            let located = inner
                .hosts
                .entry(record.pid)
                .or_insert_with(|| {
                    hosts::locate(record.pid as u32).unwrap_or(Located {
                        host: hosts::Host::Unknown,
                        ancestors: vec![],
                    })
                })
                .clone();
            record.host = host_kind(&located.host);
            record.accepts_replies = located.host.accepts_replies();
            record.host_name = located.host.display_name();
        }
        inner.last_records = records.iter().map(|r| (r.pid, r.clone())).collect();
        inner.session_homes = records
            .iter()
            .filter_map(|r| {
                home_of
                    .get(&r.pid)
                    .map(|h| (r.session_id.clone(), h.clone()))
            })
            .collect();
        inner.accounts = accounts;
        // Sessions on remote hosts, as their connections last saw them; their
        // process numbers are the host's, so none of the lookups above apply.
        let mut aliases: Vec<&String> = inner.remote.snapshots.keys().collect();
        aliases.sort();
        let remote: Vec<SessionRecord> = aliases
            .into_iter()
            .flat_map(|a| inner.remote.snapshots[a].records.clone())
            .collect();
        let remote_ids: HashSet<String> = remote.iter().map(|r| r.session_id.clone()).collect();
        records.extend(remote);
        inner.engine.ingest_records(records, t);

        let ids: Vec<String> = inner
            .engine
            .session_ids()
            .into_iter()
            .filter(|id| !remote_ids.contains(id))
            .collect();
        for id in &ids {
            self.read_transcript(&mut inner, id, home.as_deref(), t);
            if let Some(home) = &home
                && (inner.ticks % 3 == 1 || inner.team_stamps.get(id).is_some_and(Option::is_some))
            {
                Self::read_team(&mut inner, id, home, t);
            }
        }
        Self::read_pane_mates(&mut inner, &ids);
        if inner.ticks % 3 == 1 {
            for id in &ids {
                self.read_subagents(&mut inner, id, t);
                if let Some(home) = &home {
                    self.read_tasks(&mut inner, id, home, t);
                }
            }
        }
        if inner.ticks % 5 == 1 {
            inner.hooks_installed = hooks::claude_hooks_status_installed();
        }
        Self::read_cowork(&mut inner, t);
        Self::read_cline(&mut inner, home.as_deref(), t);
        Self::read_goose(&mut inner, home.as_deref(), t);
        Self::read_aider(&mut inner, home.as_deref(), t);
        self.release_stale_hooks(&mut inner, t);
        self.publish(&mut inner, t)
    }

    /// Reads Goose's session store while its switch is on (#313): every tick
    /// while one of its sessions is listed, else when the store changed or
    /// every few ticks. Its sessions are matched to the `goose` processes
    /// that run them; one whose process is gone leaves the list.
    fn read_goose(inner: &mut Inner, home: Option<&Path>, t: Time) {
        let policy = inner.engine.policy();
        let alive = |pid: i32| hosts::process::is_running(pid as u32);
        let (Some(home), false) = (home, inner.hidden_agents.contains(&models::Provider::Goose))
        else {
            if !inner.goose.is_empty() {
                let events = inner.goose.scan(
                    &[],
                    &HashMap::new(),
                    &HashMap::new(),
                    t,
                    policy,
                    &alive,
                    &|_| Vec::new(),
                    &|_, _| false,
                );
                for event in events {
                    inner.hook_agents.ingest(event, t);
                }
            }
            return;
        };
        let database = super::goose::database(home, &super::goose::process_env);
        let stamp: Vec<Option<std::time::SystemTime>> = [
            database.clone(),
            PathBuf::from(format!("{}-wal", database.to_string_lossy())),
        ]
        .iter()
        .map(|p| std::fs::metadata(p).and_then(|m| m.modified()).ok())
        .collect();
        if inner.goose.is_empty() && stamp == inner.goose_stamp && !inner.ticks.is_multiple_of(3) {
            return;
        }
        inner.goose_stamp = stamp.clone();
        let processes = if stamp.iter().any(Option::is_some) {
            super::goose::processes()
        } else {
            Vec::new()
        };
        let records = if processes.is_empty() {
            Vec::new()
        } else {
            super::goose::records(&database)
        };
        let owners = super::goose::owners(&processes, &records, t, &super::goose::standard_path);
        let listed: Vec<super::goose::Record> = records
            .into_iter()
            .filter(|r| owners.contains_key(&r.id))
            .collect();
        let ids: Vec<String> = listed.iter().map(|r| r.id.clone()).collect();
        let newest = super::goose::newest(&database, &ids);
        let events = inner.goose.scan(
            &listed,
            &owners,
            &newest,
            t,
            policy,
            &alive,
            &|id| super::goose::messages(&database, id),
            &super::goose::runs_child,
        );
        for event in events {
            inner.hook_agents.ingest(event, t);
        }
    }

    /// Reads Cline's session store while its switch is on (#241): every tick
    /// while one of its sessions is listed, else when the store changed or
    /// every few ticks. Cline's hub is asked, off this thread, which CLI
    /// shows each session it runs.
    fn read_cline(inner: &mut Inner, home: Option<&Path>, t: Time) {
        let policy = inner.engine.policy();
        let alive = |pid: i32| hosts::process::is_running(pid as u32);
        let read = |path: &Path| super::cline::transcript(path);
        let (Some(home), false) = (home, inner.hidden_agents.contains(&models::Provider::Cline))
        else {
            if !inner.cline.is_empty() {
                let events = inner
                    .cline
                    .scan(&[], t, policy, &|_| None, &|_| "", &alive, &read);
                for event in events {
                    inner.hook_agents.ingest(event, t);
                }
            }
            return;
        };
        let database = super::cline::database(home, &super::cline::process_env);
        let stamp: Vec<Option<std::time::SystemTime>> = [
            database.clone(),
            PathBuf::from(format!("{}-wal", database.to_string_lossy())),
        ]
        .iter()
        .map(|p| std::fs::metadata(p).and_then(|m| m.modified()).ok())
        .collect();
        if inner.cline.is_empty() && stamp == inner.cline_stamp && !inner.ticks.is_multiple_of(3) {
            return;
        }
        inner.cline_stamp = stamp;
        let records = super::cline::records(&database);
        let hub = (!records.is_empty())
            .then(|| super::cline::hub(home))
            .flatten();
        let on_hub: HashSet<String> = records
            .iter()
            .filter(|r| hub.as_ref().is_some_and(|h| h.pid == r.pid))
            .map(|r| r.id.clone())
            .collect();
        // A hub session's CLI is asked for when it is new, then every few ticks: it
        // may have quit. A new one waits a moment for the answer, so its row shows now.
        let mut shown = inner.cline_shown.lock().unwrap().clone();
        let new = on_hub.iter().any(|id| !shown.contains_key(id));
        if let Some(hub) = hub
            && !on_hub.is_empty()
            && (new || inner.ticks.is_multiple_of(3))
            && !inner
                .cline_asking
                .swap(true, std::sync::atomic::Ordering::SeqCst)
        {
            let into = inner.cline_shown.clone();
            let asking = inner.cline_asking.clone();
            let (done, answered) = std::sync::mpsc::channel();
            std::thread::spawn(move || {
                if let Some(found) = super::cline::hub::shown(&hub, Duration::from_secs(2)) {
                    *into.lock().unwrap() = found;
                }
                asking.store(false, std::sync::atomic::Ordering::SeqCst);
                let _ = done.send(());
            });
            if new && answered.recv_timeout(Duration::from_millis(500)).is_ok() {
                shown = inner.cline_shown.lock().unwrap().clone();
            }
        }
        let events = inner.cline.scan(
            &records,
            t,
            policy,
            &|r| {
                if on_hub.contains(&r.id) {
                    shown.get(&r.id).copied()
                } else {
                    Some(r.pid)
                }
            },
            &|r| {
                if r.is_extension() {
                    super::cline::EXTENSION_CLIENT
                } else if on_hub.contains(&r.id) {
                    super::cline::HUB_CLIENT
                } else {
                    super::cline::CLI_CLIENT
                }
            },
            &alive,
            &read,
        );
        for event in events {
            inner.hook_agents.ingest(event, t);
        }
    }

    /// Looks for Aider while its switch is on (#314): its processes, each
    /// one's terminal and chat history, every tick. A terminal's screen is
    /// read only when Aider waits on the person and something changed.
    fn read_aider(inner: &mut Inner, home: Option<&Path>, t: Time) {
        let policy = inner.engine.policy();
        let read = |path: &Path| super::aider::contents(path);
        let (Some(home), false) = (home, inner.hidden_agents.contains(&models::Provider::Aider))
        else {
            if !inner.aider.is_empty() {
                let events = inner.aider.scan(
                    &[],
                    t,
                    policy,
                    &|_| PathBuf::new(),
                    &|_| super::aider::Look {
                        input: super::aider::Input::Unknown,
                        runs_command: false,
                    },
                    &|_| false,
                    &|_| None,
                    &read,
                );
                for event in events {
                    inner.hook_agents.ingest(event, t);
                }
            }
            return;
        };
        let running = super::aider::running();
        if running.is_empty() && inner.aider.is_empty() {
            return;
        }
        for process in &running {
            let pid = process.pid as i32;
            if !inner.hosts.contains_key(&pid)
                && let Some(found) = hosts::locate(process.pid)
            {
                inner.hosts.insert(pid, found);
            }
        }
        let located = inner.hosts.clone();
        let readable = |process: &super::aider::Running| {
            located
                .get(&(process.pid as i32))
                .is_some_and(|l| hosts::takes_keys(&l.host) && super::aider::reads_screen(&l.host))
        };
        let events = inner.aider.scan(
            &running,
            t,
            policy,
            &|process| {
                let environment =
                    hosts::process::environment_values(process.pid, &["AIDER_CHAT_HISTORY_FILE"]);
                super::aider::history_file(
                    &process.arguments,
                    &process.cwd,
                    &environment,
                    home,
                    &|path| std::fs::read_to_string(path).ok(),
                    &|path| path.exists(),
                )
            },
            &super::aider::look,
            &readable,
            &|process| {
                located
                    .get(&(process.pid as i32))
                    .and_then(|l| super::aider::screen(process.pid, l))
            },
            &read,
        );
        for event in events {
            inner.hook_agents.ingest(event, t);
        }
    }

    fn read_transcript(&self, inner: &mut Inner, id: &str, home: Option<&Path>, t: Time) {
        let path = match inner.transcripts.get(id).filter(|p| p.exists()) {
            Some(path) => path.clone(),
            None => {
                let Some(found) = home.and_then(|h| find_transcript(h, id)) else {
                    return;
                };
                inner.transcripts.insert(id.to_string(), found.clone());
                found
            }
        };
        let policy = inner.engine.policy();
        let tail = inner
            .tails
            .entry(path.clone())
            .or_insert_with(|| Tail::new(policy, &path));
        let mut facts = Vec::new();
        for line in tail.lines(&path, policy) {
            facts.extend(tail.reader.parse(&line, t, &NoPricing));
        }
        if !facts.is_empty() {
            inner.engine.ingest_facts(id, &facts, t);
        }
    }

    fn read_subagents(&self, inner: &mut Inner, id: &str, t: Time) {
        let Some(transcript) = inner.transcripts.get(id).cloned() else {
            return;
        };
        let folder = transcript.with_extension("").join("subagents");
        let Ok(entries) = std::fs::read_dir(&folder) else {
            return;
        };
        let policy = inner.engine.policy();
        let mut facts = Vec::new();
        for entry in entries.filter_map(Result::ok) {
            let path = entry.path();
            let name = path
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_default();
            if let Some(stem) = name.strip_suffix(".jsonl") {
                let tail = inner
                    .tails
                    .entry(path.clone())
                    .or_insert_with(|| Tail::new(policy, &path));
                for line in tail.lines(&path, policy) {
                    facts.extend(tail.reader.parse(&line, t, &NoPricing));
                }
                let meta = folder.join(format!("{stem}.meta.json"));
                if !inner.metas_read.contains(&meta)
                    && let Ok(data) = std::fs::read(&meta)
                    && data.len() <= 64 * 1024
                {
                    inner.metas_read.insert(meta);
                    let agent = stem.strip_prefix("agent-").unwrap_or(stem);
                    if let Some(fact) = transcript::subagent_info(&data, agent, policy) {
                        facts.push(fact);
                    }
                }
            }
        }
        if !facts.is_empty() {
            inner.engine.ingest_facts(id, &facts, t);
        }
    }

    /// The agent team a session leads, from its config file; none once the
    /// file is gone (#311).
    fn read_team(inner: &mut Inner, id: &str, home: &Path, t: Time) {
        let found = registry::homes(home)
            .into_iter()
            .map(|claude| super::teams::config_path(&claude, id))
            .find_map(|path| {
                let stamp = path.metadata().and_then(|m| m.modified()).ok()?;
                Some((path, stamp))
            });
        let stamp = found.as_ref().map(|(_, stamp)| *stamp);
        if inner.team_stamps.get(id) == Some(&stamp) {
            return;
        }
        inner.team_stamps.insert(id.to_owned(), stamp);
        let config = found.and_then(|(path, _)| {
            let data = std::fs::read(&path)
                .ok()
                .filter(|d| d.len() <= 256 * 1024)?;
            super::teams::parse_config(&data, id)
        });
        inner.engine.ingest_team(id, config, t);
    }

    /// Pane teammates' transcripts: one that ended on an API error failed
    /// (#311). Links of leads no longer listed are let go.
    fn read_pane_mates(inner: &mut Inner, ids: &[String]) {
        // A miss is looked up again at the next hook of a session without a record.
        inner
            .pane_links
            .retain(|_, link| link.as_ref().is_some_and(|l| ids.contains(&l.lead)));
        let links: Vec<PaneLink> = inner.pane_links.values().flatten().cloned().collect();
        for link in links {
            if let Some(path) = &link.transcript {
                let failed = super::teams::ends_on_error(path);
                inner.engine.pane_failed(&link.lead, &link.name, failed);
            }
        }
    }

    fn read_tasks(&self, inner: &mut Inner, id: &str, home: &Path, t: Time) {
        let policy = inner.engine.policy();
        // With agent teams on, the list sits under the team's name (#311).
        let folders = registry::homes(home).into_iter().flat_map(|claude| {
            [
                claude.join("tasks").join(id),
                super::teams::tasks_folder(&claude, id),
            ]
        });
        for folder in folders {
            let Ok(entries) = std::fs::read_dir(&folder) else {
                continue;
            };
            let files: Vec<PathBuf> = entries
                .filter_map(Result::ok)
                .map(|e| e.path())
                .filter(|p| p.extension().is_some_and(|x| x == "json"))
                .take(500)
                .collect();
            let newest = files
                .iter()
                .filter_map(|p| p.metadata().and_then(|m| m.modified()).ok())
                .max();
            if newest.is_none() || inner.task_stamps.get(id) == newest.as_ref() {
                return;
            }
            inner.task_stamps.insert(id.to_string(), newest.unwrap());
            let contents: Vec<Vec<u8>> =
                files.iter().filter_map(|p| std::fs::read(p).ok()).collect();
            let fact = transcript::tasks(&contents, policy);
            let fact = models::TranscriptFact::Tasks(fact.unwrap_or_default());
            inner.engine.ingest_facts(id, &[fact], t);
            return;
        }
    }

    /// Lets go of hooks whose question is gone: answered in the terminal,
    /// the turn moved on, the hook process killed, or nearly timed out.
    /// Drops hook agents' sessions whose process quit, and lets go of
    /// OpenCode requests and listeners nobody waits on any more.
    fn release_agents(&self, inner: &mut Inner, t: Time) {
        inner
            .hook_agents
            .prune(t, |pid| hosts::process::is_running(pid as u32));
        let hermes: std::collections::HashSet<String> = inner
            .hook_agents
            .entries()
            .filter(|e| e.provider == models::Provider::Hermes)
            .map(|e| e.session_id.clone())
            .collect();
        inner.hermes_places.keep(&hermes);
        self.end_cancelled_kiro_turns(inner, t);
        settle_terminal_asks(inner, t);
        self.end_declined_codebuddy_turns(inner, t);
        self.end_closed_minimax_waits(inner, t);
        // Qwen Code stops waiting for its hook after a minute and asks in its
        // own dialog, which the island then answers with keys (#239). The
        // island lets CodeBuddy's and TRAE CLI's go a little before their hook
        // times out (#319, #317), and MiniMax's before the ten seconds MiniMax
        // gives its hook (#320).
        let dialogs: Vec<(String, String)> = inner
            .agent_pending
            .iter()
            .filter(|(request, p)| {
                inner.hook_agents.entry(&p.session).is_some_and(|e| {
                    let limit = match e.provider {
                        models::Provider::Qwen => super::qwen::HOLD_LIMIT,
                        models::Provider::Codebuddy => super::codebuddy::HOLD_LIMIT,
                        // Command Code's mod lets its dialog ask once the island lets go (#324).
                        models::Provider::Commandcode => super::commandcode::HOLD_LIMIT,
                        models::Provider::Minimax => super::minimax::HOLD_LIMIT,
                        // TRAE CLI asks in its own dialog once its hook answered nothing (#317).
                        models::Provider::Traecli => super::trae::HOLD_LIMIT,
                        _ => return false,
                    };
                    t - p.since >= limit
                        && e.permission
                            .as_ref()
                            .is_some_and(|q| &q.request_id == *request)
                })
            })
            .map(|(r, p)| (r.clone(), p.session.clone()))
            .collect();
        for (request, session) in dialogs {
            inner.agent_pending.remove(&request);
            inner.hook_agents.move_to_dialog(&session, &request);
        }
        let stale: Vec<String> = inner
            .agent_pending
            .iter()
            .filter(|(request, p)| {
                inner
                    .hook_agents
                    .entry(&p.session)
                    .and_then(|e| e.permission.as_ref())
                    .is_none_or(|perm| &perm.request_id != *request)
                    || t - p.since > HOOK_PATIENCE
                    // Qoder stops its hook once the person answered in its own
                    // dialog: the request is settled there (#318).
                    || (inner
                        .hook_agents
                        .entry(&p.session)
                        .is_some_and(|e| e.provider == models::Provider::Qoder)
                        && p.connection
                            .peer_pid
                            .is_some_and(|pid| !hosts::process::is_running(pid)))
            })
            .map(|(r, _)| r.clone())
            .collect();
        for request in stale {
            if let Some(p) = inner.agent_pending.remove(&request) {
                inner.hook_agents.resolve(&p.session, &request);
            }
        }
        inner
            .listeners
            .retain(|pid, _| hosts::process::is_running(*pid as u32));
        inner
            .proxied
            .retain(|_, proxy| hosts::process::is_running(*proxy));
    }

    /// One event of Gemini CLI, Copilot CLI, Cursor, OpenCode, Pi, Mistral Vibe,
    /// Devin CLI or Google Antigravity.
    fn on_agent(&self, connection: HookConnection) {
        let t = now();
        let mut inner = self.inner.lock().unwrap();
        let Some(decoded) = hook_agents::decode(&connection.payload, t, inner.engine.policy())
        else {
            return;
        };
        let Some(provider) = decoded.provider else {
            return;
        };
        if inner.hidden_agents.contains(&provider) {
            return;
        }
        // Qwen Code's helpers after a turn, and its idle notes inside one,
        // aren't the session's (#239).
        if provider == models::Provider::Qwen
            && let Some(session) = decoded.events.first().map(|e| e.session_id.clone())
        {
            if decoded
                .events
                .iter()
                .any(|e| matches!(e.kind, hook_agents::Kind::Ended))
            {
                inner.qwen_turns.forget(&session);
            } else if let Some(fact) = decoded.qwen
                && !inner
                    .qwen_turns
                    .keep(&session, decoded.turn.as_deref(), fact, t)
            {
                return;
            }
        }
        if provider == models::Provider::Codebuddy
            && let Some(session) = decoded.events.first().map(|e| e.id())
            && let Some(path) = decoded.transcript.clone().filter(|p| !p.is_empty())
        {
            inner.codebuddy_transcripts.insert(session, path);
        }
        // The agent is the process above the hook and its shells; OpenCode's
        // plugin writes from inside it.
        let chain: Vec<(u32, String)> = connection
            .peer_pid
            .and_then(hosts::process::ancestors)
            .unwrap_or_default()
            .into_iter()
            .map(|e| (e.pid, e.name))
            .collect();
        let mut pid = if decoded.from_proxy {
            0
        } else {
            hook_agents::agent_process(&chain, decoded.pid)
        };
        // Kiro CLI's hooks run in its agent server, which has no terminal or
        // console: its terminal UI above it has (#238).
        if provider == models::Provider::Kiro && pid > 0 {
            pid = super::kiro::terminal_process(&chain, pid as u32) as i32;
        }
        // Grok CLI's hook may outlive the shell that ran it (Windows'
        // PowerShell doesn't wait for this app): Grok names its own process.
        if provider == models::Provider::Grok
            && pid == decoded.pid
            && let Some(path) = decoded.transcript.as_deref()
            && let Some(session) = decoded.events.first().map(|e| e.session_id.clone())
            && let Some(own) = hook_agents::grok_session_pid(Path::new(path), &session)
        {
            pid = own;
        }
        // So may TRAE CLI's on Windows, for the same reason: the TRAE CLI
        // in the session's folder is its (#317).
        if provider == models::Provider::Traecli
            && pid == decoded.pid
            && let Some(cwd) = decoded.events.first().and_then(|e| e.cwd.as_deref())
            && let Some(own) = super::trae::cli_process(cwd)
        {
            pid = own;
        }
        if let Some(attached) = &decoded.attached {
            if let Some(proxy) = connection.peer_pid {
                inner
                    .proxied
                    .insert(hook_agents::id(provider, attached), proxy);
            }
            return;
        }
        if decoded.listens {
            inner.listeners.insert(pid, connection);
            return;
        }
        let mut connection = Some(connection);
        // A prompt whose agent reads what its hook answers: the request for a
        // last line for the island (#658), never where nobody may sit.
        if decoded.permission.is_none()
            && self.short_summary() == super::sentence::Mode::Ask
            && inner.engine.policy().previews
            && let Some(asking) = connection.as_ref()
            && let Some(ask) = super::sentence_ask::read(&asking.payload)
            && !inner.remote.is_peer(asking.peer_pid)
            && !decoded
                .events
                .first()
                .map(|event| event.id())
                .or_else(|| Some(hook_agents::id(provider, ask.session.as_deref()?)))
                .is_some_and(|id| {
                    let cwd = decoded.events.first().and_then(|e| e.cwd.as_deref());
                    hidden_session(&inner, &id, cwd)
                })
            && let Some(answer) = ask.answer(|| {
                // Amp runs its plugins in a process of their own, which names Amp's.
                let agent = if provider == models::Provider::Amp {
                    decoded.pid
                } else {
                    pid
                };
                super::running::command_line(u32::try_from(agent).unwrap_or(0))
            })
            && let Some(asking) = connection.take()
        {
            let _ = asking.reply(&answer);
        }
        // A request the person chose Always proceed for goes ahead now (#234).
        let mut proceeded: Option<String> = None;
        // A hidden session's ask goes back to its own prompt: the hook is let
        // go unanswered, and nothing waits on the island (#310).
        if let Some((session, request)) = &decoded.permission
            && hidden_session(
                &inner,
                &hook_agents::id(provider, session),
                decoded.events.first().and_then(|e| e.cwd.as_deref()),
            )
        {
            drop(connection.take());
            proceeded = Some(request.clone());
        }
        // The person's approval rules come first (#513): Deny and Allow
        // answer the held hook at once, and nothing waits on the island. Ask
        // keeps the card, past Always proceed.
        let mut kept_by_rule = false;
        if let Some((session, request)) = &decoded.permission
            && connection.is_some()
            && let Some(asked) = allowable(&decoded.events, request)
            && let Some(outcome) = super::rules::ruling(
                provider,
                decoded
                    .events
                    .first()
                    .and_then(|e| e.cwd.as_deref())
                    .unwrap_or(""),
                &asked,
                inner
                    .remote
                    .of_peer(connection.as_ref().and_then(|c| c.peer_pid)),
            )
            && {
                kept_by_rule = outcome.action == super::rules::Action::Ask;
                !kept_by_rule
            }
            && let Some(body) = agent_reply(
                provider,
                if outcome.action == super::rules::Action::Deny {
                    &Decision::Deny
                } else {
                    &Decision::Allow
                },
            )
            && let Some(connection) = connection.take()
        {
            if let Some(old) = inner.agent_pending.remove(request) {
                drop(old);
            }
            let _ = connection.reply(&body);
            super::auto_mode::LOG.add(
                super::auto_mode::LetThrough::ruled(&asked, t, &outcome),
                &hook_agents::id(provider, session),
            );
            proceeded = Some(request.clone());
        }
        if let Some((session, request)) = &decoded.permission
            && !kept_by_rule
            && let Some(reason) = super::auto_mode::settings().passes(provider, false)
            && let Some(asked) = allowable(&decoded.events, request)
            && let Some(body) = agent_reply(provider, &Decision::Allow)
            && let Some(connection) = connection.take()
        {
            if let Some(old) = inner.agent_pending.remove(request) {
                drop(old);
            }
            let _ = connection.reply(&body);
            super::auto_mode::LOG.add(
                super::auto_mode::LetThrough::of(&asked, t, reason),
                &hook_agents::id(provider, session),
            );
            proceeded = Some(request.clone());
        }
        if let Some((session, request)) = &decoded.permission
            && let Some(connection) = connection.take()
        {
            inner
                .inspection
                .invalidate(&hook_agents::id(provider, session));
            inner.agent_pending.insert(
                request.clone(),
                AgentPending {
                    connection,
                    session: hook_agents::id(provider, session),
                    since: t,
                    input: decoded.input.clone(),
                    suggestions: decoded.suggestions.clone(),
                },
            );
            if provider == models::Provider::Minimax
                && let Some(wake) = self.wake.lock().unwrap().clone()
            {
                // MiniMax gives its hook ten seconds: the island lets it go in
                // time for MiniMax to ask in its own dialog, whatever the tick (#320).
                thread::spawn(move || {
                    thread::sleep(Duration::from_secs_f64(super::minimax::HOLD_LIMIT + 0.05));
                    let _ = wake.send(());
                });
            }
        }
        drop(connection);
        let previews = inner.engine.policy().previews;
        // For the diagnostics journal (#230): each session's state before these events.
        let mut heard: Vec<HeardEvent> = Vec::new();
        let mut before: HashMap<String, Option<models::SessionPhase>> = HashMap::new();
        for event in &decoded.events {
            let id = event.id();
            let phase = phase_of(&inner, &id);
            before.entry(id).or_insert(phase);
        }
        // OpenCode 2's events come from its background server, whose folder is no session's (#424).
        let opencode_server = hook_agents::opencode_served(decoded.version.as_deref());
        for mut event in decoded.events {
            // Let through: nothing waits on the person (#234).
            if let hook_agents::Kind::Permission(p) | hook_agents::Kind::HeldPermission(p) =
                &event.kind
                && proceeded.as_deref() == Some(p.request_id.as_str())
            {
                continue;
            }
            // Qwen Code's dialog for a question or plan the island shows a card for (#239).
            if provider == models::Provider::Qwen
                && matches!(event.kind, hook_agents::Kind::Question)
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .is_some_and(|e| e.permission.is_some())
            {
                continue;
            }
            // CodeBuddy Code's dialog: for a tool the island let go, its card
            // stays; a question or a plan is read from the transcript and
            // shown as one (#319).
            if provider == models::Provider::Codebuddy
                && matches!(event.kind, hook_agents::Kind::Question)
            {
                if inner
                    .hook_agents
                    .entry(&event.id())
                    .is_some_and(|e| e.permission.is_some())
                {
                    continue;
                }
                if let Some(tool) = decoded.dialog_tool.as_deref()
                    && let Some(path) = decoded.transcript.as_deref()
                    && let Some(asked) =
                        super::codebuddy::asked(tool, Path::new(path), event.cwd.as_deref(), t)
                {
                    event.kind = hook_agents::Kind::Permission(asked);
                }
            }
            if provider == models::Provider::Minimax {
                let entry = inner.hook_agents.entry(&event.id());
                match &event.kind {
                    // MiniMax tells its model with every prompt: only a change is news.
                    hook_agents::Kind::Model(m)
                        if entry.is_some_and(|e| e.model() == Some(m.as_str())) =>
                    {
                        continue;
                    }
                    // MiniMax stops the turn as its question or plan review
                    // opens, and waits there: the session waits on the person (#320).
                    hook_agents::Kind::Stopped { .. }
                        if super::minimax::waits_after_stop(
                            entry.and_then(|e| e.permission.as_ref()),
                        ) =>
                    {
                        continue;
                    }
                    hook_agents::Kind::Permission(asked)
                        if super::minimax::waits_after_stop(Some(asked)) =>
                    {
                        let folder = minimax_folder(if pid > 0 { pid } else { event.pid });
                        inner
                            .minimax_waits
                            .insert(event.id(), (asked.request_id.clone(), folder));
                    }
                    hook_agents::Kind::Prompt(_)
                    | hook_agents::Kind::Stopped { .. }
                    | hook_agents::Kind::Ended => {
                        inner.minimax_waits.remove(&event.id());
                    }
                    _ => {}
                }
            }
            // Qoder names its model with nearly every event: only a change is news (#318).
            if provider == models::Provider::Qoder
                && let hook_agents::Kind::Model(model) = &event.kind
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .is_some_and(|e| e.model() == Some(model.as_str()))
            {
                continue;
            }
            // So does the IDE its client.
            if provider == models::Provider::Qoder
                && let hook_agents::Kind::Client(client) = &event.kind
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .is_some_and(|e| e.client.as_deref() == Some(client.as_str()))
            {
                continue;
            }
            // TRAE CLI names its model with every event: only a change is news (#317).
            if provider == models::Provider::Traecli
                && let hook_agents::Kind::Model(model) = &event.kind
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .is_some_and(|e| e.model() == Some(model.as_str()))
            {
                continue;
            }
            // CodeBuddy tells its client and model with every event: only a change is news.
            if provider == models::Provider::Codebuddy
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .is_some_and(|e| match &event.kind {
                        hook_agents::Kind::Client(c) => e.client.as_deref() == Some(c.as_str()),
                        hook_agents::Kind::Model(m) => e.model() == Some(m.as_str()),
                        _ => false,
                    })
            {
                continue;
            }
            // A session run through the proxy is answered there: Vibe's hooks only hear of its requests.
            if provider == models::Provider::Vibe
                && !decoded.from_proxy
                && inner.proxied.contains_key(&event.id())
                && matches!(
                    event.kind,
                    hook_agents::Kind::Permission(_) | hook_agents::Kind::Question
                )
            {
                continue;
            }
            event.pid = if pid > 0 { pid } else { event.pid };
            // Hermes's gateway runs its hooks: the session's client and folder
            // come from Hermes's own notes, and a chat it answers isn't listed (#244).
            if provider == models::Provider::Hermes {
                let hermes_home = hooks::installer::home_dir()
                    .map(|h| super::hermes::home(&h))
                    .unwrap_or_default();
                let fresh = matches!(
                    event.kind,
                    hook_agents::Kind::Prompt(_)
                        | hook_agents::Kind::Stopped { .. }
                        | hook_agents::Kind::Started
                );
                if event.kind == hook_agents::Kind::Ended {
                    inner.hermes_places.forget(&event.session_id);
                }
                let lookup = super::hermes::Lookup {
                    record: &|s| super::hermes::record(s, &hermes_home),
                    notes: &|| super::hermes::notes(&hermes_home),
                    running: &super::hermes::running,
                    app: &super::hermes::app,
                    alive: &|p| hosts::process::is_running(p as u32),
                };
                let Some(place) = inner
                    .hermes_places
                    .place(&event.session_id, t, fresh, &lookup)
                else {
                    continue;
                };
                event.pid = place.pid;
                event.cwd = place.record.as_ref().and_then(|r| r.cwd.clone());
                // Where the session is shown, as Hermes recorded it when it was made.
                if let Some(client) = place
                    .record
                    .as_ref()
                    .and_then(|r| r.client())
                    .filter(|c| super::hermes::CLIENTS.contains(c))
                    && inner
                        .hook_agents
                        .entry(&event.id())
                        .is_none_or(|e| e.client.as_deref() != Some(client))
                {
                    let mut shown = event.clone();
                    shown.kind = hook_agents::Kind::Client(client.to_owned());
                    inner.hook_agents.ingest(shown, t);
                }
                // A title is made from the prompt: only read with previews on.
                if previews && let Some(title) = place.record.as_ref().and_then(|r| r.title.clone())
                {
                    let mut named = event.clone();
                    named.kind = hook_agents::Kind::Title(title);
                    inner.hook_agents.ingest(named, t);
                }
                // Hermes's hooks carry no reply: with previews on, its state.db tells the last one.
                if previews
                    && let hook_agents::Kind::Stopped {
                        last_text: None,
                        failed,
                    } = event.kind
                {
                    event.kind = hook_agents::Kind::Stopped {
                        last_text: super::hermes::last_reply(&event.session_id, &hermes_home),
                        failed,
                    };
                }
            }
            // Devin CLI names no folder: the agent's own is the session's.
            if event.cwd.is_none()
                && event.pid > 0
                && !(event.provider == models::Provider::Opencode && opencode_server)
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .is_none_or(|e| e.cwd.is_empty())
            {
                // The root is no folder: a process an app started sits there (#319).
                event.cwd = hosts::process::metadata(event.pid as u32)
                    .map(|m| m.cwd)
                    .filter(|c| !c.is_empty() && c != "/");
            }
            // A Qwen Code session heard first after its start: its log names the model (#239).
            if provider == models::Provider::Qwen
                && matches!(
                    event.kind,
                    hook_agents::Kind::Prompt(_) | hook_agents::Kind::Stopped { .. }
                )
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .is_none_or(|e| e.model().is_none())
                && let Some(model) = decoded
                    .transcript
                    .as_deref()
                    .and_then(|path| super::qwen::model(Path::new(path)))
            {
                let mut named = event.clone();
                named.kind = hook_agents::Kind::Model(model);
                inner.hook_agents.ingest(named, t);
            }
            if provider == models::Provider::Kiro {
                self.kiro_details(&mut inner, &mut event, previews, t);
            }
            if provider == models::Provider::Kimi {
                // Kimi tells its client with every event: only a change is news.
                if let hook_agents::Kind::Client(client) = &event.kind
                    && inner
                        .hook_agents
                        .entry(&event.id())
                        .is_some_and(|e| e.client.as_deref() == Some(client.as_str()))
                {
                    continue;
                }
                let kimi = hooks::installer::home_dir().map(|home| super::kimi::folder(&home));
                // A session whose hooks Kimi Code's server runs is held there,
                // and answered there (#240).
                if let Some(kimi) = &kimi
                    && inner
                        .hook_agents
                        .entry(&event.id())
                        .is_none_or(|e| e.client.is_none())
                    && super::kimi::serving(event.pid.max(0) as u32, kimi, &|pid| {
                        hosts::process::is_running(pid)
                    })
                    .is_some()
                {
                    let mut held = event.clone();
                    held.kind = hook_agents::Kind::Client(super::kimi::KAP_CLIENT.into());
                    inner.hook_agents.ingest(held, t);
                }
                // A turn's end: the model that answered, and with previews on
                // its answer, from the session's log.
                if let hook_agents::Kind::Stopped {
                    last_text: None,
                    failed,
                } = event.kind
                    && let Some(folder) = kimi
                        .as_deref()
                        .and_then(|k| super::kimi::session_folder_in(&event.session_id, k))
                {
                    let (model, reply) =
                        super::kimi::last_turn(&super::kimi::wire(&folder), previews);
                    if let Some(model) = model
                        && inner
                            .hook_agents
                            .entry(&event.id())
                            .is_none_or(|e| e.model() != Some(model.as_str()))
                    {
                        let mut named = event.clone();
                        named.kind = hook_agents::Kind::Model(model);
                        inner.hook_agents.ingest(named, t);
                    }
                    if reply.is_some() {
                        event.kind = hook_agents::Kind::Stopped {
                            last_text: reply,
                            failed,
                        };
                    }
                }
            }
            if provider == models::Provider::Droid
                && let Some(path) = decoded.transcript.as_deref()
            {
                // The model can change at any prompt: the session's own settings name it (#242).
                if matches!(
                    event.kind,
                    hook_agents::Kind::Prompt(_)
                        | hook_agents::Kind::Stopped { .. }
                        | hook_agents::Kind::Started
                ) && let Some(home) = hooks::installer::home_dir()
                    && let Some(model) = super::droid::model(Path::new(path), &home)
                    && inner
                        .hook_agents
                        .entry(&event.id())
                        .is_none_or(|e| e.model() != Some(model.as_str()))
                {
                    let mut named = event.clone();
                    named.kind = hook_agents::Kind::Model(model);
                    inner.hook_agents.ingest(named, t);
                }
                // Droid's Stop names its reply: with previews on, its transcript holds the text.
                if previews
                    && let hook_agents::Kind::Stopped {
                        last_text: None,
                        failed,
                    } = event.kind
                    && let Some(message) = decoded.reply_id.as_deref()
                {
                    event.kind = hook_agents::Kind::Stopped {
                        last_text: super::droid::reply(Path::new(path), message),
                        failed,
                    };
                }
            }
            // Grok names its mode with every hook: only a change is news.
            if let hook_agents::Kind::NoAsk(no_ask) = event.kind
                && inner
                    .hook_agents
                    .entry(&event.id())
                    .map_or(!no_ask, |e| e.no_ask() == no_ask)
            {
                continue;
            }
            // Grok's hooks name the model only for xAI's own: its session's summary names any.
            if provider == models::Provider::Grok
                && matches!(
                    event.kind,
                    hook_agents::Kind::Prompt(_) | hook_agents::Kind::Stopped { .. }
                )
                && let Some(summary) = decoded
                    .transcript
                    .as_deref()
                    .and_then(|path| hook_agents::grok_summary(Path::new(path)))
            {
                let known = inner.hook_agents.entry(&event.id());
                let model = known
                    .is_none_or(|e| e.model().is_none())
                    .then(|| hook_agents::grok_model_in(&summary))
                    .flatten();
                // Its title settles over the first turns, and `/rename` changes it.
                let title = previews
                    .then(|| hook_agents::grok_title_in(&summary))
                    .flatten()
                    .filter(|title| known.and_then(|e| e.title()) != Some(title));
                // `/effort` changes how hard it thinks between turns.
                let effort = hook_agents::grok_effort_in(&summary)
                    .filter(|effort| known.and_then(|e| e.effort()) != Some(effort));
                for kind in model
                    .map(hook_agents::Kind::Model)
                    .into_iter()
                    .chain(title.map(hook_agents::Kind::Title))
                    .chain(effort.map(hook_agents::Kind::Effort))
                {
                    let mut named = event.clone();
                    named.kind = kind;
                    inner.hook_agents.ingest(named, t);
                }
            }
            // What the session used so far, once a turn ended; a limit it ran
            // into is looked up in the plan (#602).
            if provider == models::Provider::Grok {
                match event.kind {
                    hook_agents::Kind::Stopped { .. } => self.read_grok_usage(&event),
                    hook_agents::Kind::Failed { rate_limited: true } => {
                        if let Some(usage) = self.app.try_state::<crate::agent_usage::State>() {
                            crate::agent_usage::check_grok(&usage);
                        }
                    }
                    _ => {}
                }
            }
            // Vibe's hooks carry no reply: with previews on, its session's log tells the last one.
            if provider == models::Provider::Vibe
                && previews
                && let hook_agents::Kind::Stopped {
                    last_text: None,
                    failed,
                } = event.kind
                && let Some(folder) = &decoded.transcript
            {
                event.kind = hook_agents::Kind::Stopped {
                    last_text: hook_agents::vibe_last_reply(Path::new(folder)),
                    failed,
                };
            }
            // Antigravity's hooks carry no reply: with previews on, its transcript tells the last one.
            if provider == models::Provider::Antigravity
                && previews
                && let hook_agents::Kind::Stopped {
                    last_text: None,
                    failed,
                } = event.kind
                && let Some(path) = &decoded.transcript
            {
                event.kind = hook_agents::Kind::Stopped {
                    last_text: hook_agents::antigravity_last_reply(Path::new(path)),
                    failed,
                };
            }
            if let hook_agents::Kind::PermissionSettled(request) = &event.kind {
                // Answered in OpenCode itself: its plugin stops waiting too.
                let id = event.id();
                let settled: Vec<String> = inner
                    .agent_pending
                    .iter()
                    .filter(|(key, p)| {
                        p.session == id && request.as_ref().is_none_or(|r| r == *key)
                    })
                    .map(|(key, _)| key.clone())
                    .collect();
                for key in settled {
                    inner.agent_pending.remove(&key);
                }
            }
            // Gemini CLI's and Copilot CLI's dialogs: what the second choice
            // offers, and whether this release's dialog takes the island's keys (#417).
            let mut terminal_ask: Option<(bool, String, Time, Option<TerminalLog>)> = None;
            if matches!(
                provider,
                models::Provider::Gemini | models::Provider::Copilot
            ) && let hook_agents::Kind::Permission(asked) = &mut event.kind
            {
                let version = if provider == models::Provider::Copilot {
                    decoded.version.clone()
                } else {
                    gemini_version(&mut inner, if pid > 0 { pid } else { event.pid })
                };
                let answered_here =
                    super::terminal_approvals::supports(provider, version.as_deref());
                let mut log = None;
                if provider == models::Provider::Gemini
                    && let Some(path) = decoded.transcript.as_deref()
                {
                    // Gemini's settings and trusted folders say whether its dialog offers Always here.
                    let folder = event.cwd.clone().unwrap_or_default();
                    if asked.offers_always
                        && !super::terminal_approvals::gemini_settings(path).is_some_and(|s| {
                            super::terminal_approvals::gemini_allows_always(&s, &folder)
                        })
                    {
                        asked.offers_always = false;
                    }
                    log = Some(TerminalLog {
                        path: PathBuf::from(path),
                        copilot: None,
                    });
                } else if provider == models::Provider::Copilot
                    && let Some(home) = hooks::installer::home_dir()
                    && let Some(path) = super::terminal_approvals::copilot_events(
                        &hook_agents::installer::copilot_folder(&home),
                        &event.session_id,
                    )
                {
                    let ask = super::terminal_approvals::copilot_ask(
                        &super::terminal_approvals::tail(&path, 64 * 1024),
                        Some(asked.since),
                    );
                    if ask.as_ref().is_some_and(|a| a.offers_always) {
                        asked.offers_always = true;
                    }
                    log = Some(TerminalLog {
                        path,
                        copilot: ask.map(|a| a.request),
                    });
                }
                terminal_ask = Some((answered_here, asked.request_id.clone(), asked.since, log));
            }
            heard.push((
                event.provider,
                event.id(),
                crate::diagnostics::journal::agent_label(&event.kind),
            ));
            let id = event.id();
            inner.hook_agents.ingest(event, t);
            if let Some((answered_here, request, since, log)) = terminal_ask {
                if !answered_here {
                    crate::diagnostics::log::info(
                        "sessions",
                        &format!(
                            "{}: this release's dialog is answered in the agent",
                            provider.key()
                        ),
                    );
                    inner.hook_agents.keep_in_agent(&id, &request);
                }
                if let Some(log) = log {
                    inner.terminal_asks.insert(
                        id,
                        TerminalAsk {
                            request,
                            log,
                            since,
                        },
                    );
                }
            }
        }
        self.publish(&mut inner, t);
        for (provider, id, label) in heard {
            crate::diagnostics::journal::record(crate::diagnostics::journal::make(
                provider,
                label,
                &id,
                before.get(&id).copied().flatten(),
                phase_of(&inner, &id),
                chrono::Utc::now(),
            ));
        }
    }

    fn release_stale_hooks(&self, inner: &mut Inner, t: Time) {
        let stale: Vec<String> = inner
            .pending
            .iter()
            .filter(|(request, p)| {
                !inner.engine.holds(request, &p.session)
                    || p.connection
                        .peer_pid
                        .is_some_and(|pid| !hosts::process::is_running(pid))
                    || t - p.since > HOOK_PATIENCE
            })
            .map(|(request, _)| request.clone())
            .collect();
        for request in stale {
            // Dropping the connection sends nothing: Claude Code asks in the terminal.
            inner.pending.remove(&request);
            inner.engine.resolve_permission(&request);
        }
    }

    /// Sends the island a snapshot and any notices; true while busy.
    fn codex(&self) -> Option<Arc<CodexClient>> {
        self.codex.lock().unwrap().clone()
    }

    /// A page opened a session, or went back to its list: that conversation
    /// goes out with the snapshots from now on, the first one at once.
    fn show_chat(&self, page: &str, session: Option<&str>) {
        let changed = note_page(&mut self.chat_pages.lock().unwrap(), page, session);
        if changed && let Some(wake) = self.wake.lock().unwrap().clone() {
            let _ = wake.send(());
        }
    }

    /// The sessions some page has open; a page that closed has none.
    fn chats_shown(&self) -> HashSet<String> {
        shown_by(&mut self.chat_pages.lock().unwrap(), |page| {
            self.app.get_webview_window(page).is_some()
        })
    }

    /// This PC's Codex and every host's.
    fn codex_clients(&self) -> Vec<Arc<CodexClient>> {
        let mut clients: Vec<Arc<CodexClient>> = self.codex().into_iter().collect();
        let remote = self.remote_codex.lock().unwrap();
        let mut aliases: Vec<&String> = remote.keys().collect();
        aliases.sort();
        clients.extend(aliases.into_iter().map(|a| remote[a].clone()));
        clients
    }

    /// The Codex client a session's thread belongs to.
    fn codex_owner(&self, session: &str) -> Option<Arc<CodexClient>> {
        self.codex_clients().into_iter().find(|c| c.owns(session))
    }

    /// Reads Cowork's session files while its switch is on: every tick
    /// while one of its sessions works or waits, otherwise every few (#246).
    fn read_cowork(inner: &mut Inner, t: Time) {
        if !inner.cowork_read || !inner.claude_desktop_shown {
            return;
        }
        let busy = inner
            .cowork_rows
            .iter()
            .any(|s| s.phase.is_active() || s.phase.is_waiting());
        if !busy && inner.ticks % 3 != 1 {
            return;
        }
        let policy = inner.engine.policy();
        let (rows, events) = inner.cowork.scan(
            &super::claude_desktop::cowork_folders(),
            t,
            policy,
            super::claude_desktop::is_running(),
        );
        inner.cowork_rows = rows;
        inner.cowork_events.extend(events);
    }

    fn publish(&self, inner: &mut Inner, t: Time) -> bool {
        let mut snapshot = inner.engine.snapshot(t);
        // The Code tab's sessions follow the Claude app's switch (#246).
        if !inner.claude_desktop_shown {
            let hidden: HashSet<String> = snapshot
                .sessions
                .iter()
                .filter(|s| s.origin == Some(super::claude_desktop::Origin::Desktop))
                .map(|s| s.id.clone())
                .collect();
            snapshot.sessions.retain(|s| !hidden.contains(&s.id));
            snapshot.events.retain(|e| !hidden.contains(event_id(e)));
        }
        snapshot.sessions.extend(inner.cowork_rows.iter().cloned());
        snapshot.events.append(&mut inner.cowork_events);
        if let Some(home) = hooks::installer::home_dir() {
            for session in &mut snapshot.sessions {
                inner.agent_colors.decorate(session, &home, t);
            }
        }
        for codex in self.codex_clients() {
            let (sessions, events) = codex.snapshot(t, inner.engine.policy());
            snapshot.sessions.extend(sessions);
            snapshot.events.extend(events);
        }
        #[cfg(any(windows, target_os = "linux"))]
        for local in &inner.local_codex {
            if !snapshot.sessions.iter().any(|s| s.id == local.id) {
                let mut session = super::codex::local::as_session(local, inner.engine.policy());
                if let Some(located) = hosts::locate(local.pid) {
                    session.host = host_kind(&located.host);
                    session.host_name = located.host.display_name();
                    // Orca keeps a reply to a working chat until its turn
                    // ends; a terminal's Codex may be asking something (#630).
                    session.accepts_replies = if local.chat {
                        located.host.accepts_replies()
                    } else {
                        session.phase == models::SessionPhase::Idle
                            && hosts::types_codex(&located.host)
                    };
                }
                snapshot.sessions.push(session);
            }
        }
        {
            let Inner {
                hook_agents,
                hosts: located,
                openclaw_terminal,
                branches,
                hidden_agents,
                engine,
                ..
            } = &mut *inner;
            let policy = engine.policy();
            // OpenClaw's sessions run in its gateway; its terminal UI is where they show (#316).
            if !hook_agents
                .entries()
                .any(|e| e.provider == models::Provider::Openclaw)
            {
                *openclaw_terminal = (0.0, None);
            } else if t - openclaw_terminal.0 >= 3.0 {
                let found = super::openclaw::terminal(&super::openclaw::terminals())
                    .and_then(hosts::locate);
                *openclaw_terminal = (t, found);
            }
            let openclaw_host = openclaw_terminal.1.as_ref();
            for entry_pid in hook_agents.pids() {
                if entry_pid > 0
                    && !located.contains_key(&entry_pid)
                    && let Some(found) = hosts::locate(entry_pid as u32)
                {
                    located.insert(entry_pid, found);
                }
            }
            let located = &*located;
            let branch = |folder: &str| -> Option<String> {
                let fresh = branches
                    .get(folder)
                    .filter(|(_, at)| t - at < 10.0)
                    .map(|(b, _)| b.clone());
                fresh.unwrap_or_else(|| hook_agents::read_branch(folder))
            };
            if hook_agents.awaits_grok_limit(t) {
                let plan = self
                    .app
                    .try_state::<crate::agent_usage::State>()
                    .and_then(|usage| crate::agent_usage::grok_plan(&usage, t));
                hook_agents.grok_plan_read(plan, t);
            }
            let (sessions, events) = hook_agents.snapshot(
                t,
                policy,
                |entry| {
                    let host = if entry.provider == models::Provider::Openclaw {
                        openclaw_host
                    } else if hook_agents::in_opencode_server(entry) {
                        // OpenCode 2's server runs every session: it shows in none (#424).
                        None
                    } else {
                        located.get(&entry.pid)
                    };
                    let kind = host
                        .map(|l| host_kind(&l.host))
                        .unwrap_or(HostKind::Unknown);
                    // OpenCode, Pi, OpenClaw, Amp, DeepSeek Harness, Command Code, MiMo Code, Oh My Pi and Kilo Code take
                    // replies through their plugin; Cursor's and Antigravity's apps keep their own chat, so
                    // only `cursor-agent` and `agy` in a terminal take one.
                    let accepts = match entry.provider {
                        models::Provider::Opencode
                        | models::Provider::Pi
                        | models::Provider::Openclaw
                        | models::Provider::Amp
                        | models::Provider::Deepseek
                        | models::Provider::Commandcode
                        | models::Provider::Mimo
                        | models::Provider::Ohmypi
                        | models::Provider::Kilo => true,
                        // Cline's extension takes a reply only in its own panel;
                        // a session its hub runs takes one through the hub (#241).
                        models::Provider::Cline
                            if entry.client.as_deref() == Some(super::cline::EXTENSION_CLIENT) =>
                        {
                            false
                        }
                        models::Provider::Cline
                            if entry.client.as_deref() == Some(super::cline::HUB_CLIENT) =>
                        {
                            true
                        }
                        // Kimi Code's server takes them for `kimi web` and its
                        // app; its VS Code extension only in its own panel (#240).
                        models::Provider::Kimi
                            if entry.client.as_deref() == Some(super::kimi::KAP_CLIENT) =>
                        {
                            true
                        }
                        models::Provider::Kimi
                            if entry.client.as_deref() == Some(super::kimi::VSCODE_CLIENT) =>
                        {
                            false
                        }
                        // Goose's app and editors keep their chat in their own window (#313).
                        models::Provider::Goose
                            if entry.client.as_deref() != Some(super::goose::CLI_CLIENT) =>
                        {
                            false
                        }
                        models::Provider::Cursor | models::Provider::Antigravity => {
                            matches!(
                                kind,
                                HostKind::WindowsTerminal
                                    | HostKind::Conhost
                                    | HostKind::Wezterm
                                    | HostKind::Tmux
                                    | HostKind::Zellij
                                    | HostKind::Herdr
                                    | HostKind::Kitty
                                    | HostKind::Alacritty
                                    | HostKind::Warp
                                    | HostKind::LinuxTab
                                    | HostKind::Orca
                                    | HostKind::OrcaChat
                            )
                        }
                        _ => host.is_some_and(|l| l.host.accepts_replies()),
                    };
                    hook_agents::Place {
                        host: kind,
                        takes_keys: host.is_some_and(|l| hosts::takes_keys(&l.host)),
                        accepts_replies: accepts,
                        host_name: host.and_then(|l| l.host.display_name()),
                    }
                },
                branch,
            );
            for session in &sessions {
                branches.insert(session.cwd.clone(), (session.branch.clone(), t));
            }
            snapshot.sessions.extend(
                sessions
                    .into_iter()
                    .filter(|s| !hidden_agents.contains(&s.provider)),
            );
            snapshot.events.extend(events);
        }
        if let Some(sample) = &inner.sample {
            snapshot.sessions.push(sample.clone());
        }
        snapshot.events.append(&mut inner.sample_events);
        let mut sessions = self.with_background(inner, snapshot.sessions, t);
        // What each turn that ended did and wants (#658), before the sort:
        // one that ended on a question goes above the other finished ones.
        super::sentence::decorate(&mut sessions, self.short_summary(), t, |id| {
            inner.stopped.contains_key(id)
        });
        let mut sessions = models::sorted(sessions);
        // The branch as the checkout has it now, so a checkout inside a
        // session shows on its row; a host's sessions keep what it said.
        inner.heads.retain(|_, (_, at)| t - *at < HEAD_FRESH * 4.0);
        for session in &mut sessions {
            session.windows_folder =
                super::wsl::windows_folder(session.remote.as_deref(), &session.cwd);
            if session.remote.is_some() || session.cwd.is_empty() {
                continue;
            }
            let head = match inner.heads.get(&session.cwd) {
                Some((head, at)) if t - at < HEAD_FRESH => head.clone(),
                _ => {
                    let head = hook_agents::read_head(&session.cwd);
                    inner.heads.insert(session.cwd.clone(), (head.clone(), t));
                    head
                }
            };
            session.branch = hook_agents::live_branch(session.branch.take(), &head);
        }
        // The account each Claude session runs under, and its name while
        // more than one is in use (#216).
        for session in &mut sessions {
            if session.provider == models::Provider::Claude && session.remote.is_none() {
                session.account = inner.session_homes.get(&session.id).cloned().or_else(|| {
                    session
                        .background
                        .as_ref()
                        .and_then(|b| b.config_home.clone())
                });
            }
        }
        if let Some(home) = hooks::installer::home_dir() {
            let mut labels = super::accounts::labels(&sessions, &inner.accounts, &home);
            // A second Codex home and a tool added by hand say which they are (#236).
            let page = hooks::page::settings();
            for (id, label) in hooks::page::labels(&sessions, &page.folders, &page.tools) {
                labels.entry(id).or_insert(label);
            }
            for session in &mut sessions {
                session.account_label = labels.get(&session.id).cloned();
            }
        }
        for session in &mut sessions {
            session.account_id = session
                .account
                .as_deref()
                .map(|a| super::accounts::canonical(Path::new(a)));
        }
        // How full each Claude session's context is, against its model's window (#308).
        for session in &mut sessions {
            let Some(context) = session.context else {
                continue;
            };
            let window = session
                .model
                .as_deref()
                .and_then(|model| context_window(inner, session.account.as_deref(), model, t));
            session.context = Some(context.with_window(window));
        }
        super::accounts::note_in_use(&sessions, &inner.accounts);
        // Asks an approval rule answers leave before anything shows them (#513).
        {
            let Inner {
                ruled, rule_queue, ..
            } = &mut *inner;
            let queued = rule_queue.len();
            let choices = super::auto_mode::settings();
            rule_asks(
                ruled,
                rule_queue,
                &mut sessions,
                &mut snapshot.events,
                t,
                |session, ask| {
                    let ruling = super::rules::ruling(
                        session.provider,
                        &session.cwd,
                        ask,
                        session.remote.as_deref(),
                    );
                    OwnAnswer::of(session, ask, ruling, &choices)
                },
            );
            if rule_queue.len() > queued
                && let Some(wake) = self.wake.lock().unwrap().clone()
            {
                let _ = wake.send(());
            }
        }
        // What the island let through for each session (#234).
        let listed: HashSet<String> = sessions.iter().map(|s| s.id.clone()).collect();
        super::auto_mode::LOG.prune(&listed, t);
        super::auto_mode::LOG.decorate(&mut sessions);
        // What was answered from the phone (#214).
        crate::phone::answers::LOG.prune(&listed, t);
        crate::phone::answers::LOG.decorate(&mut sessions);
        // What each session left running, with its ports (#440), and the
        // sessions kept as ended while what they left runs: before quiet,
        // so those take the person's mute and hide too.
        super::running::decorate(&mut sessions, t);
        // Muted and hidden by the person, one by one or by folder (#310).
        super::quiet::decorate(&mut sessions, &inner.quiet_marks, &super::quiet::rules());
        self.continue_after_limits(inner, &mut sessions, t);
        self.run_schedule(inner, &sessions, t);
        self.update_keep_awake(&sessions, t);
        inner.risks.assess(&mut sessions, t);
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
        inner.inspection.retain(&live);
        let counts = SessionCounts::of(&sessions);
        let busy = sessions
            .iter()
            .any(|s| s.phase.is_active() || s.phase.is_waiting());
        // What the island can stop or compact, and what it stopped (#309).
        inner.stopped.retain(|id, at| {
            sessions
                .iter()
                .find(|s| &s.id == id)
                // A turn that began after the stop clears "stopped by you".
                .is_some_and(|s| s.turn_started.is_none_or(|began| began <= *at + 1.0))
        });
        for session in &mut sessions {
            session.can_stop = stop_target(inner, session).is_ok();
            session.can_compact = compact_target(inner, session).is_ok();
            session.stopped_at = inner.stopped.get(&session.id).copied();
        }
        let teams = inner.engine.teams(t);
        // Every page parses each snapshot again, and the list and the closed
        // island need no conversation: a long session's whole chat, hundreds
        // of kilobytes, went out with every reading for nothing.
        let held = hold_chats(&mut sessions, &self.chats_shown());
        let published = Published {
            sessions: &sessions,
            teams,
            counts,
            previews: inner.engine.policy().previews,
            can_start: inner.can_start,
            background_available: inner.background_available,
            can_start_codex: inner.can_start_codex,
            startable_agents: inner.startable_agents.clone(),
            hooks_installed: inner.hooks_installed,
            scheduled: inner.schedule.starts(),
            queued: inner.schedule.prompts(),
        };
        let _ = self.app.emit("sessions://snapshot", &published);
        // Back before the phone's threads and the stored sessions read them.
        restore_chats(&mut sessions, held);
        // Requests reach the phone while the person is away (#214). A
        // session kept as ended is gone there: its thread closes as before.
        if sessions.iter().any(|s| s.ended.is_some()) {
            let live: Vec<Session> = sessions
                .iter()
                .filter(|s| s.ended.is_none())
                .cloned()
                .collect();
            crate::phone::publish(&live);
        } else {
            crate::phone::publish(&sessions);
        }
        for event in &snapshot.events {
            let _ = self.app.emit::<&SessionEvent>("sessions://event", event);
        }
        // Codex is heard through its app-server, not hooks: what the
        // diagnostics journal keeps of it is each thread's change of state.
        for session in sessions.iter().filter(|s| s.codex_server()) {
            let before = inner
                .sessions
                .iter()
                .find(|s| s.id == session.id)
                .map(|s| s.phase);
            if before != Some(session.phase) {
                crate::diagnostics::journal::record(crate::diagnostics::journal::make(
                    models::Provider::Codex,
                    (if before.is_none() { "listed" } else { "update" }, None),
                    &session.id,
                    before,
                    Some(session.phase),
                    chrono::Utc::now(),
                ));
            }
        }
        crate::usage_stats::note_sessions(&sessions);
        // The AI page shows Grok's turns as these hooks tell them: its own
        // files say only what a turn that ended used (#602).
        if let Some(usage) = self.app.try_state::<crate::agent_usage::State>() {
            crate::agent_usage::follow_grok_turns(&usage, &sessions);
        }
        super::pictures::follow(&sessions, inner.engine.policy().previews);
        inner.sessions = sessions;
        busy
    }

    /// Asks Grok CLI what a session used, on a thread of its own: `grok usage`
    /// reads the session's own ledger and tells nobody (#602).
    fn read_grok_usage(&self, event: &hook_agents::AgentEvent) {
        let Some(service) = self.app.try_state::<Shared>().map(|s| s.inner().clone()) else {
            return;
        };
        let mut told = event.clone();
        thread::spawn(move || {
            // The CLI writes the turn into the ledger as it ends.
            thread::sleep(Duration::from_millis(700));
            let Some((tokens, cost)) = crate::agent_usage::grok_session(&told.session_id) else {
                return;
            };
            told.kind = hook_agents::Kind::Usage {
                key: "grok".to_owned(),
                tokens: models::Tokens {
                    input: tokens.input,
                    output: tokens.output,
                    cache_read: tokens.cache_read,
                    cache_write: tokens.cache_write,
                    reasoning: tokens.reasoning,
                },
                cost,
            };
            let mut inner = service.inner.lock().unwrap();
            // Closed meanwhile: nothing brings it back.
            if inner.hook_agents.entry(&told.id()).is_none() {
                return;
            }
            let t = now();
            inner.hook_agents.ingest(told, t);
            service.publish(&mut inner, t);
        });
    }

    /// Settings › Sessions › Short summary (#658).
    fn short_summary(&self) -> super::sentence::Mode {
        self.app
            .try_state::<crate::prefs::Prefs>()
            .map(|prefs| prefs.short_summary())
            .unwrap_or_default()
    }

    /// What a prompt sent to an agent straight from the island asks for on
    /// top (#658): the last line, while the setting wants it and previews
    /// would show it.
    fn request_for(&self, prompt: &str) -> Option<&'static str> {
        (self.short_summary() == super::sentence::Mode::Ask
            && self.inner.lock().unwrap().engine.policy().previews
            && super::sentence::takes_request(prompt))
        .then_some(super::sentence::REQUEST)
    }

    /// Short summary changed (#658): the sentences follow it at once.
    pub(crate) fn refresh_summaries(&self) {
        let mut inner = self.inner.lock().unwrap();
        let t = now();
        self.publish(&mut inner, t);
    }

    /// Plans each continue after a limit and sends the ones due (#511). The
    /// reply goes on its own thread: the reply path takes the lock again.
    fn continue_after_limits(&self, inner: &mut Inner, sessions: &mut [Session], t: Time) {
        let (mode, text) = self
            .app
            .try_state::<crate::prefs::Prefs>()
            .map(|prefs| prefs.continue_after_limit())
            .unwrap_or_default();
        let due = inner.resumer.step(sessions, mode, t);
        if due.is_empty() {
            return;
        }
        let Some(service) = self.app.try_state::<Shared>().map(|s| s.inner().clone()) else {
            return;
        };
        thread::spawn(move || {
            for due in due {
                let refusal = service.reply(&due.session, &text, &[]);
                crate::diagnostics::log::info(
                    "sessions",
                    &format!(
                        "continued after the limit{}: {}",
                        if due.late { ", late" } else { "" },
                        refusal.unwrap_or("sent")
                    ),
                );
                let mut inner = service.inner.lock().unwrap();
                inner.resumer.finished(&due.session, refusal);
                let t = now();
                service.publish(&mut inner, t);
            }
        });
    }

    /// Starts the scheduled sessions whose time came and sends the prompts
    /// whose turn ended (#512). Both go on their own thread: the start and
    /// reply paths take the lock again.
    fn run_schedule(&self, inner: &mut Inner, sessions: &[Session], t: Time) {
        let due = inner.schedule.step(sessions, t);
        if due.is_empty() {
            return;
        }
        let Some(service) = self.app.try_state::<Shared>().map(|s| s.inner().clone()) else {
            return;
        };
        let starts: Vec<(String, super::scheduled::StartRequest)> = due
            .starts
            .iter()
            .filter_map(|id| Some((id.clone(), inner.schedule.start(id)?.request.clone())))
            .collect();
        thread::spawn(move || {
            for (id, request) in starts {
                let failure = start_scheduled(&service, &id, request);
                crate::diagnostics::log::info(
                    "sessions",
                    &format!(
                        "scheduled start: {}",
                        failure.as_deref().unwrap_or("started")
                    ),
                );
            }
            for (id, session, text) in due.prompts {
                let refusal = service.reply(&session, &text, &[]);
                crate::diagnostics::log::info(
                    "sessions",
                    &format!("queued prompt: {}", refusal.unwrap_or("sent")),
                );
                let mut inner = service.inner.lock().unwrap();
                let t = now();
                inner.schedule.sent(&id, refusal, t);
                service.publish(&mut inner, t);
            }
        });
    }

    fn update_keep_awake(&self, sessions: &[Session], time: Time) {
        let enabled = self
            .app
            .try_state::<crate::prefs::Prefs>()
            .is_some_and(|prefs| prefs.keep_awake_while_agents_work());
        crate::keep_awake::update_agents(&self.app, enabled, sessions, time);
    }

    pub(crate) fn refresh_keep_awake(&self) {
        let inner = self.inner.lock().unwrap();
        self.update_keep_awake(&inner.sessions, now());
    }

    /// Where each listed session runs, for a diagnostics file (#230).
    pub(crate) fn host_names(&self) -> Vec<String> {
        self.inner
            .lock()
            .unwrap()
            .sessions
            .iter()
            .map(|s| s.host_name.clone().unwrap_or_else(|| "unknown".into()))
            .collect()
    }

    /// Each remote host's state in a word or two, for a diagnostics file (#230).
    pub(crate) fn remote_states(&self, aliases: &[String]) -> Vec<(String, String)> {
        self.remote_statuses(aliases)
            .into_iter()
            .map(|status| {
                let state = match &status.state {
                    None => "off".to_string(),
                    Some(state) => state_kind(state),
                };
                (status.alias, state)
            })
            .collect()
    }

    // MARK: Background sessions

    /// Asks Agent View for its sessions, when it is time to or `force`d after
    /// an action. `claude` takes a moment, so it runs off the ticker's thread.
    fn list_background_jobs(service: &Arc<Self>, force: bool) {
        let homes = {
            let mut inner = service.inner.lock().unwrap();
            let t = now();
            let every = if inner.background_jobs.is_empty() {
                JOBS_EVERY_QUIETLY
            } else {
                JOBS_EVERY
            };
            if inner.listing_jobs
                || (!force && inner.jobs_listed.is_some_and(|listed| t - listed < every))
            {
                return;
            }
            inner.listing_jobs = true;
            inner.jobs_listed = Some(t);
            hooks::installer::home_dir()
                .map(|home| registry::homes(&home))
                .unwrap_or_default()
        };
        let service = service.clone();
        thread::spawn(move || {
            let can_start = background::executable().is_some();
            let can_start_codex = crate::agent_usage::codex_executable().is_some();
            // Each found agent is connected, and a switched-off one taken out, by itself.
            // The switches are read from the settings themselves, so a sync
            // before they reach the service never connects one turned off.
            if let Some(prefs) = service.app.try_state::<crate::prefs::Prefs>() {
                sync_agent_hooks(&crate::prefs::hidden_agents(&prefs.get()));
            }
            let startable_agents: Vec<&'static str> = models::Provider::HOOK_AGENTS
                .iter()
                .filter(|p| {
                    hook_agents::starts_with_prompt(**p)
                        && hook_agents::command_name(**p).is_some_and(|name| {
                            crate::agent_usage::agent_executable(name).is_some()
                        })
                })
                .map(|p| p.key())
                .collect();
            let turned_off =
                background::is_on(std::env::var(background::DISABLE_VARIABLE).ok().as_deref())
                    || homes.iter().any(|home| {
                        std::fs::read(home.join("settings.json"))
                            .is_ok_and(|data| background::settings_disable(&data))
                    });
            let mut jobs = Vec::new();
            let mut listed = false;
            if !turned_off {
                let arguments = ["agents", "--json", "--all"].map(str::to_owned);
                for home in homes.iter().filter(|home| home.join("sessions").is_dir()) {
                    let path = home.to_string_lossy().into_owned();
                    let Some(output) =
                        background::claude(&arguments, Some(&path), None, Duration::from_secs(15))
                    else {
                        continue;
                    };
                    if !output.ok {
                        continue;
                    }
                    if let Some(found) = background::decode(&output.out, Some(&path)) {
                        listed = true;
                        jobs.extend(found);
                    }
                }
            }
            let mut inner = service.inner.lock().unwrap();
            let t = now();
            let alive: Vec<String> = inner
                .background_jobs
                .iter()
                .filter(|job| !job.ended())
                .map(|job| job.id.clone())
                .collect();
            let endings = background::endings(&jobs, &inner.background_endings, &alive, t);
            inner.background_endings = endings;
            inner.background_jobs = jobs;
            inner.listing_jobs = false;
            inner.can_start = can_start;
            inner.can_start_codex = can_start_codex;
            inner.startable_agents = startable_agents;
            inner.background_available = listed;
            service.publish(&mut inner, t);
        });
    }

    /// The sessions with what Agent View adds: each one's state, and rows for
    /// those whose process has ended.
    fn with_background(
        &self,
        inner: &mut Inner,
        mut sessions: Vec<Session>,
        t: Time,
    ) -> Vec<Session> {
        for session in &mut sessions {
            let id = session.id.clone();
            if session.background.is_some() {
                super::apart::remember(session);
            }
            let Some(details) = session.background.as_mut() else {
                continue;
            };
            if let Some(job) = inner
                .background_jobs
                .iter()
                .find(|job| job.session_id == id)
            {
                details.state = job.state;
                details.config_home = job.config_home.clone();
            }
            if let Some(branch) = &session.branch {
                inner.background_branches.insert(id, branch.clone());
            }
        }
        let listed: HashSet<&str> = sessions.iter().map(|s| s.id.as_str()).collect();
        let others: Vec<background::Job> = inner
            .background_jobs
            .iter()
            .filter(|job| !listed.contains(job.session_id.as_str()))
            .cloned()
            .collect();
        let ended: Vec<Session> = background::kept(&others, &inner.background_endings, t)
            .into_iter()
            .map(|job| {
                let at = inner.background_endings.get(&job.id).copied().unwrap_or(t);
                background::ended_session(
                    job,
                    at,
                    inner.background_branches.get(&job.session_id).cloned(),
                )
            })
            .collect();
        sessions.extend(ended);
        sessions
    }

    fn background_of(&self, session: &str) -> Option<background::BackgroundDetails> {
        let inner = self.inner.lock().unwrap();
        inner
            .sessions
            .iter()
            .find(|s| s.id == session)
            .and_then(|s| s.background.clone())
    }

    // MARK: Hooks

    fn on_hook(&self, connection: HookConnection) {
        // `openbar notify`/`ask`, scripts and MCP clients (#410).
        if crate::external::protocol::is_external(&connection.payload) {
            // Only this computer's own processes: on Linux a remote host's
            // forwarded hooks come in on the same socket, from its `ssh`.
            if self
                .inner
                .lock()
                .unwrap()
                .remote
                .is_peer(connection.peer_pid)
            {
                return;
            }
            return crate::external::island::receive(&self.app, connection);
        }
        if hook_agents::is_envelope(&connection.payload) {
            return self.on_agent(connection);
        }
        // Devin CLI and Grok CLI run the hooks in Claude Code's settings too;
        // their sessions are heard through hooks of their own, so these are
        // let go unanswered.
        if hook_agents::is_grok_payload(&connection.payload)
            || hook_agents::is_devin_payload(&connection.payload)
            || connection
                .peer_pid
                .and_then(hosts::process::ancestors)
                .is_some_and(|chain| {
                    let chain: Vec<(u32, String)> =
                        chain.into_iter().map(|e| (e.pid, e.name)).collect();
                    let agent = hook_agents::agent_process(&chain, 0);
                    chain.iter().any(|(pid, name)| {
                        *pid as i32 == agent && hook_agents::is_devin_process(name)
                    })
                })
        {
            return;
        }
        let request_id = format!("{:032x}", rand_id());
        let mut inner = self.inner.lock().unwrap();
        let policy = inner.engine.policy();
        let Some(mut message) =
            HookMessage::decode(&connection.payload, &request_id, now(), policy)
        else {
            return;
        };
        // A teammate in a pane of its own keeps no registry record: its hooks
        // tell its lead's team how it is, and it is never a row (#311).
        if inner.engine.record(&message.fact.session_id).is_none()
            && let Some(link) = pane_link(&mut inner, &message.fact.session_id, connection.peer_pid)
        {
            if let Some(path) = &message.transcript
                && let Some(Some(known)) = inner.pane_links.get_mut(&message.fact.session_id)
            {
                known.transcript = Some(PathBuf::from(path));
            }
            inner
                .engine
                .pane_hook(&link.lead, &link.name, &message.fact.event, now());
            if matches!(message.fact.event, HookEvent::TeamTasks) {
                inner.task_stamps.remove(&link.lead);
            }
            return;
        }
        if matches!(
            message.fact.event,
            HookEvent::TeamTasks | HookEvent::TeammateIdle { .. }
        ) {
            inner.task_stamps.remove(&message.fact.session_id);
        }
        // With the Claude app's switch off, its Code tab's sessions are left
        // to the app, which asks there as it would without the island (#246).
        if !inner.claude_desktop_shown
            && super::claude_desktop::is_code_tab(
                inner
                    .engine
                    .record(&message.fact.session_id)
                    .and_then(|r| r.entrypoint.as_deref()),
            )
        {
            return;
        }
        let mut connection = Some(connection);
        // A hidden session's permission goes back to Claude Code's own prompt:
        // never held for the island (#310).
        if message.is_permission_request() && hidden_session(&inner, &message.fact.session_id, None)
        {
            drop(connection.take());
            message = message.settled();
        }
        // The person's approval rules come first (#513): Deny answers at
        // once with a reason Claude Code reads, Allow lets it through, and
        // nothing waits on the island or the phone. Ask keeps the card, even
        // for a session that would otherwise run without asking.
        let mut kept_by_rule = false;
        if connection.is_some()
            && let Some(asked) = message.lets_through()
        {
            let cwd =
                serde_json::from_slice::<serde_json::Value>(&connection.as_ref().unwrap().payload)
                    .ok()
                    .and_then(|v| v.get("cwd").and_then(|c| c.as_str()).map(str::to_owned))
                    .or_else(|| {
                        inner
                            .engine
                            .record(&message.fact.session_id)
                            .map(|r| r.cwd.clone())
                    })
                    .unwrap_or_default();
            let remote = inner
                .remote
                .of_peer(connection.as_ref().and_then(|c| c.peer_pid));
            let outcome = super::rules::ruling(models::Provider::Claude, &cwd, asked, remote);
            kept_by_rule = outcome
                .as_ref()
                .is_some_and(|o| o.action == super::rules::Action::Ask);
            if let Some(outcome) = outcome
                && outcome.action != super::rules::Action::Ask
            {
                let body = if outcome.action == super::rules::Action::Deny {
                    hook_message::rule_deny_reply(&outcome.message())
                } else {
                    hook_message::reply(
                        &Decision::Allow,
                        None,
                        None,
                        message.approval_input.as_ref(),
                    )
                };
                if let Some(connection) = connection.take() {
                    let _ = connection.reply(&body);
                }
                super::auto_mode::LOG.add(
                    super::auto_mode::LetThrough::ruled(asked, now(), &outcome),
                    &message.fact.session_id,
                );
                message = message.settled();
            }
        }
        // A session that runs without asking is never held (#234): its tool
        // goes ahead now, and its page lists it.
        if connection.is_some()
            && !kept_by_rule
            && let Some(asked) = message.lets_through()
        {
            let mode = message.fact.mode.clone().or_else(|| {
                inner
                    .engine
                    .mode(&message.fact.session_id)
                    .map(str::to_owned)
            });
            if let Some(reason) = super::auto_mode::settings().passes(
                models::Provider::Claude,
                super::auto_mode::is_auto_claude(mode.as_deref()),
            ) {
                let body = hook_message::reply(
                    &Decision::Allow,
                    None,
                    None,
                    message.approval_input.as_ref(),
                );
                if let Some(connection) = connection.take() {
                    let _ = connection.reply(&body);
                }
                super::auto_mode::LOG.add(
                    super::auto_mode::LetThrough::of(asked, now(), reason),
                    &message.fact.session_id,
                );
                message = message.settled();
            }
        }
        let permission = message.is_permission_request();
        // A remote session's transcript is on its host, read through its connection.
        let remote = inner
            .remote
            .is_peer(connection.as_ref().and_then(|c| c.peer_pid));
        if !remote && let Some(path) = &message.transcript {
            inner
                .transcripts
                .insert(message.fact.session_id.clone(), PathBuf::from(path));
        }
        // A background job started in the same turn is seen before "Done".
        if !remote && matches!(message.fact.event, HookEvent::Stopped { .. }) {
            let id = message.fact.session_id.clone();
            let home = hooks::installer::home_dir();
            self.read_transcript(&mut inner, &id, home.as_deref(), now());
        }
        let session = message.fact.session_id.clone();
        let label = crate::diagnostics::journal::claude_label(&message.fact.event);
        let before = phase_of(&inner, &session);
        let heard = session.clone();
        let modes = match &message.fact.event {
            HookEvent::PermissionRequested(asked) => asked.plan_modes.clone(),
            _ => Vec::new(),
        };
        inner.engine.ingest_hook(message.fact, now());
        if permission && let Some(connection) = connection {
            inner.pending.insert(
                request_id,
                Pending {
                    connection,
                    session,
                    suggestions: message.suggestions,
                    question_input: message.question_input,
                    approval_input: message.approval_input,
                    plan_modes: modes,
                    since: now(),
                },
            );
        } else if let Some(connection) = connection {
            // Everything but a permission is answered at once: with nothing,
            // or, for a prompt, with what Claude Code reads out of sight: the
            // hint for one from the phone (#497), and the request for a last
            // line for the island (#658).
            let hint =
                super::phone_hint::hint_for(&connection.payload, &mut inner.phone_origins, now());
            let request = (self.short_summary() == super::sentence::Mode::Ask
                && inner.engine.policy().previews
                && super::sentence::asks_for(&connection.payload)
                && claude_attended(&inner, &heard)
                && !hidden_session(&inner, &heard, None))
            .then_some(super::sentence::REQUEST);
            let texts: Vec<&str> = hint.into_iter().chain(request).collect();
            if texts.is_empty() {
                drop(connection);
            } else {
                let _ = connection.reply(&super::phone_hint::hook_reply(&texts));
            }
        }
        let t = now();
        self.publish(&mut inner, t);
        crate::diagnostics::journal::record(crate::diagnostics::journal::make(
            models::Provider::Claude,
            label,
            &heard,
            before,
            phase_of(&inner, &heard),
            chrono::Utc::now(),
        ));
    }

    // MARK: Actions

    /// Sends the answers approval rules gave to asks already published
    /// (#513), as a click would, and lists each on its session's page. One
    /// that didn't go shows its card again.
    fn run_rules(&self) {
        let queued = std::mem::take(&mut self.inner.lock().unwrap().rule_queue);
        if queued.is_empty() {
            return;
        }
        let mut failed = Vec::new();
        for (session, ask, answer) in queued {
            use super::auto_mode::LetThrough;
            let decision = match &answer {
                OwnAnswer::Rule(outcome) if outcome.action == super::rules::Action::Deny => {
                    Decision::Deny
                }
                _ => Decision::Allow,
            };
            let revision = ask.content.as_ref().map(|c| c.metadata(&ask).revision);
            if self.answer_inspected(
                &session,
                &ask.request_id,
                decision,
                revision.as_deref(),
                None,
                Origin::Standing,
            ) {
                let through = match &answer {
                    OwnAnswer::Rule(outcome) => LetThrough::ruled(&ask, now(), outcome),
                    OwnAnswer::Proceed(reason) => LetThrough::of(&ask, now(), *reason),
                };
                super::auto_mode::LOG.add(through, &session);
            } else {
                failed.push(ask.request_id);
            }
        }
        let mut inner = self.inner.lock().unwrap();
        for request in failed {
            if let Some(r) = inner.ruled.get_mut(&request) {
                r.failed = true;
            }
        }
        let t = now();
        self.publish(&mut inner, t);
    }

    fn answer(&self, session: &str, request: &str, decision: Decision) -> bool {
        self.answer_inspected(session, request, decision, None, None, Origin::Island)
    }

    /// Answers a request from the phone (#214), as the island would, by the
    /// revision its message showed; an answer that went out is listed on
    /// the session's page.
    pub(crate) fn phone_decide(
        &self,
        session: &str,
        request: &str,
        decision: Decision,
        revision: Option<&str>,
    ) -> bool {
        let asked = {
            let inner = self.inner.lock().unwrap();
            inner
                .sessions
                .iter()
                .find(|s| s.id == session)
                .and_then(|s| {
                    s.permission
                        .iter()
                        .chain(&s.later_asks)
                        .find(|p| p.request_id == request)
                        .cloned()
                })
        };
        let entry =
            crate::phone::answers::PhoneAnswer::new(asked.as_ref(), request, &decision, now());
        // Listed before the answer goes: the snapshot it publishes is the
        // first where the request is gone, and the other channels read
        // from it how it ended.
        crate::phone::answers::LOG.add(entry.clone(), session);
        let sent = self.answer_inspected(session, request, decision, revision, None, Origin::Phone);
        if !sent {
            crate::phone::answers::LOG.withdraw(&entry, session);
        }
        let mut inner = self.inner.lock().unwrap();
        let t = now();
        self.publish(&mut inner, t);
        sent
    }

    /// A reply typed on the phone, with the pictures sent from it, into the
    /// session as if typed in the island. A session on another host can't
    /// open this computer's files (the island takes no pictures for it
    /// either), and an agent that takes only words gets the pictures' paths.
    /// `hide_code`: Don't send code on the channel it came from.
    pub(crate) fn phone_reply(
        &self,
        session: &str,
        text: &str,
        images: &[String],
        hide_code: bool,
    ) -> Option<&'static str> {
        let text = reply_text(text);
        // The agent hears that the phone gets the pictures it names (#497)
        // only while it does.
        let hinted = {
            let inner = self.inner.lock().unwrap();
            let remote = inner
                .sessions
                .iter()
                .any(|s| s.id == session && s.remote.is_some());
            super::phone_hint::goes(hide_code, inner.engine.policy().previews, remote)
        };
        // Claude Code's prompt hook tells it so; not typed, no hook comes for it.
        let noted = hinted && self.note_from_phone(session, &text);
        let refusal = self.reply_from(session, &text, images, hinted);
        if noted && refusal.is_some() {
            self.inner
                .lock()
                .unwrap()
                .phone_origins
                .forget(session, &text);
        }
        refusal
    }

    /// Notes a prompt the phone sends a Claude Code session on this
    /// computer, for its prompt hook to tell it so (#497); whether it did.
    /// Other agents, and a session on another host, which makes its files
    /// there, get nothing.
    fn note_from_phone(&self, session: &str, text: &str) -> bool {
        let mut inner = self.inner.lock().unwrap();
        let claude = inner.sessions.iter().any(|s| {
            s.id == session && s.provider == models::Provider::Claude && s.remote.is_none()
        }) && inner.hook_agents.entry(session).is_none();
        if claude {
            inner.phone_origins.note(session, text, now());
        }
        claude
    }

    /// The lock a session's keyboard is taken by in turn (#309).
    fn keyboard(&self, session: &str) -> Arc<Mutex<()>> {
        let mut keyboards = self.keyboards.lock().unwrap_or_else(|e| e.into_inner());
        // Sessions come and go: the locks no one holds go with them.
        if keyboards.len() > 64 {
            keyboards.retain(|_, lock| Arc::strong_count(lock) > 1);
        }
        keyboards.entry(session.to_owned()).or_default().clone()
    }

    /// Stops a session's turn from the phone, as the island's Stop does.
    pub(crate) fn phone_stop(&self, session: &str) -> Option<&'static str> {
        self.stop(session)
    }

    /// The agents New session lists, in its order: Claude Code, Codex, then
    /// those found on this PC that the person didn't switch off.
    pub(crate) fn phone_agents(&self) -> Vec<models::Provider> {
        let hidden = self
            .app
            .try_state::<crate::prefs::Prefs>()
            .map(|prefs| crate::prefs::hidden_agents(&prefs.get()))
            .unwrap_or_default();
        let inner = self.inner.lock().unwrap();
        let mut agents = Vec::new();
        if inner.can_start {
            agents.push(models::Provider::Claude);
        }
        if inner.can_start_codex {
            agents.push(models::Provider::Codex);
        }
        agents.extend(
            inner
                .startable_agents
                .iter()
                .filter_map(|key| models::Provider::from_key(key))
                .filter(|agent| !hidden.contains(agent)),
        );
        agents
    }

    /// Whether, and how, a session's model can change from the phone
    /// (#497): Claude Code on this computer takes its own /model typed, a
    /// Codex thread the island runs takes its settings; a terminal's Codex,
    /// a host's session and the other agents can't.
    pub(crate) fn phone_model_change(
        &self,
        session: &str,
    ) -> Option<crate::phone::bridge::ModelChange> {
        use crate::phone::bridge::ModelChange;
        if let Some(codex) = self.codex_owner(session) {
            return codex.runs_alone(session).then_some(ModelChange::Codex);
        }
        let inner = self.inner.lock().unwrap();
        let claude = inner.sessions.iter().any(|s| {
            s.id == session
                && s.provider == models::Provider::Claude
                && s.remote.is_none()
                && s.origin.is_none()
                && s.accepts_replies
        }) && inner.hook_agents.entry(session).is_none();
        claude.then_some(ModelChange::Claude)
    }

    /// Why Claude Code can't take a model now: it takes one between turns,
    /// as `/compact` goes (#309). None for any other agent.
    pub(crate) fn phone_model_refusal(&self, session: &str) -> Option<&'static str> {
        let inner = self.inner.lock().unwrap();
        let current = inner.sessions.iter().find(|s| s.id == session)?;
        if current.provider != models::Provider::Claude {
            return None;
        }
        let asking = inner.engine.permission(session).is_some()
            || inner.pending.values().any(|p| p.session == session);
        phone_refusal(current, asking)
    }

    /// Switches a session to another model and effort from its next turn
    /// (#497). Claude Code gets its own `/model` and `/effort` typed, as the
    /// person would type them (never a prompt: no hint, no title), and counts
    /// as switched only once its transcript says so; a Codex thread the
    /// island runs takes them as its settings. `model` None is the agent's
    /// default; `effort` None leaves it, "" is the model's own. `expected` is
    /// the model's name, as Claude Code says it.
    pub(crate) fn phone_change_model(
        &self,
        session: &str,
        model: Option<&str>,
        effort: Option<&str>,
        expected: Option<&str>,
    ) -> crate::phone::bridge::ModelSwitch {
        use crate::phone::bridge::{ModelChange, ModelSwitch};
        let _one_at_a_time = SWITCHES.lock().unwrap_or_else(|e| e.into_inner());
        match self.phone_model_change(session) {
            Some(ModelChange::Codex) => {
                let changed = self
                    .codex_owner(session)
                    .is_some_and(|codex| codex.change_settings(session, model, effort));
                if changed {
                    ModelSwitch::Switched
                } else {
                    ModelSwitch::Refused("unreachable")
                }
            }
            Some(ModelChange::Claude) => {
                let Some(commands) = background::model_commands(model, effort) else {
                    return ModelSwitch::Refused("unreachable");
                };
                if let Some(why) = self.phone_model_refusal(session) {
                    return ModelSwitch::Refused(why);
                }
                let (transcript, settings) = {
                    let inner = self.inner.lock().unwrap();
                    let Some(current) = inner.sessions.iter().find(|s| s.id == session) else {
                        return ModelSwitch::Refused("unreachable");
                    };
                    let home = hooks::installer::home_dir().unwrap_or_default();
                    let config_home = current.account.clone().or_else(|| {
                        current
                            .background
                            .as_ref()
                            .and_then(|b| b.config_home.clone())
                    });
                    (
                        inner.transcripts.get(session).cloned(),
                        background::model_switch::settings_files(
                            config_home.as_deref(),
                            &current.cwd,
                            &home,
                            &background::model_switch::managed_folder(),
                        ),
                    )
                };
                let settings: Vec<Vec<u8>> = settings
                    .iter()
                    .filter_map(|path| std::fs::read(path).ok())
                    .collect();
                let hook_asks = background::model_switch::hook_asks(&settings);
                for (index, command) in commands.iter().enumerate() {
                    let failed = |why| {
                        if index == 0 {
                            ModelSwitch::Refused(why)
                        } else {
                            ModelSwitch::ModelOnly
                        }
                    };
                    // The dialog the command before asked closes a moment after
                    // Return; the island's look says so a moment later.
                    if index > 0
                        && !background::model_switch::wait_until(
                            16,
                            std::time::Duration::from_millis(250),
                            || self.takes_a_command(session),
                        )
                    {
                        return ModelSwitch::ModelOnly;
                    }
                    let offset = transcript
                        .as_ref()
                        .and_then(|t| std::fs::metadata(t).ok())
                        .map_or(0, |m| m.len());
                    if let Some(refusal) = self.reply_from(session, command, &[], false) {
                        return failed(refusal);
                    }
                    let name = if command.starts_with("/model") {
                        "model"
                    } else {
                        "effort"
                    };
                    let outcome = self.await_switch(
                        session,
                        name,
                        expected.filter(|_| name == "model"),
                        transcript.as_deref(),
                        offset,
                        hook_asks,
                    );
                    if outcome != Some(background::model_switch::Outcome::Switched) {
                        return if index == 0 {
                            ModelSwitch::Unchanged
                        } else {
                            ModelSwitch::ModelOnly
                        };
                    }
                }
                ModelSwitch::Switched
            }
            None => ModelSwitch::Refused("unreachable"),
        }
    }

    fn in_orca_chat(&self, session: &str) -> bool {
        let inner = self.inner.lock().unwrap();
        inner
            .sessions
            .iter()
            .any(|s| s.id == session && s.host == HostKind::OrcaChat)
    }

    /// Whether, and how, a session's mode can change from the phone (#497):
    /// the sessions whose model can. Claude Code cycles where Shift+Tab goes
    /// alone and its screen is read after every press.
    pub(crate) fn phone_mode_change(
        &self,
        session: &str,
    ) -> Option<crate::phone::bridge::ModeChange> {
        use crate::phone::bridge::{ModeChange, ModelChange};
        match self.phone_model_change(session)? {
            ModelChange::Codex => Some(ModeChange::Codex),
            // Claude Code takes /plan in a terminal alone, and an Orca chat
            // has none to press Shift+Tab in either (#630).
            ModelChange::Claude if self.in_orca_chat(session) => None,
            ModelChange::Claude => {
                let cycles = self.background_of(session).is_some() || {
                    let inner = self.inner.lock().unwrap();
                    inner
                        .sessions
                        .iter()
                        .find(|s| s.id == session)
                        .and_then(|s| inner.hosts.get(&s.pid))
                        .is_some_and(|located| mode_cycles(&located.host))
                };
                Some(ModeChange::Claude { cycles })
            }
        }
    }

    /// Puts a session in a mode from the phone (#497). Claude Code takes
    /// Plan as `/plan` typed between turns; Default and Accept edits by
    /// Shift+Tab, only where its screen is read after every press, never at
    /// a dialog (Shift+Tab at the plan's dialog approves the plan) and never
    /// left in bypass or auto. A Codex thread the island runs takes them as
    /// its approval and sandbox from its next turn, once Codex says so.
    pub(crate) fn phone_change_mode(
        &self,
        session: &str,
        mode: crate::phone::control::Mode,
    ) -> crate::phone::bridge::ModeSwitch {
        use crate::phone::bridge::{ModeChange, ModeSwitch};
        use crate::phone::control::{self, Mode};
        // One switch at a time, as the Mac's switches queue goes: two taps'
        // keys never interleave in a session.
        let _one_at_a_time = SWITCHES.lock().unwrap_or_else(|e| e.into_inner());
        match self.phone_mode_change(session) {
            Some(ModeChange::Codex) => {
                let Some(asked) = control::codex_settings(session, mode)
                    .and_then(|params| self.codex_owner(session)?.apply_settings(session, params))
                else {
                    return ModeSwitch::Refused("unreachable");
                };
                match asked.recv_timeout(std::time::Duration::from_secs(8)) {
                    Ok(None) => ModeSwitch::Switched,
                    _ => ModeSwitch::Unchanged,
                }
            }
            Some(ModeChange::Claude { cycles }) if mode == Mode::Plan => {
                self.type_plan(session, cycles)
            }
            Some(ModeChange::Claude { cycles: true }) => self.cycle_mode(session, mode),
            Some(ModeChange::Claude { cycles: false }) | None => ModeSwitch::Refused("unreachable"),
        }
    }

    /// Why nothing may be typed or pressed in a Claude Code session right
    /// now: gone, at work, or something waiting in it, as the island last
    /// looked and as its registry says this moment.
    fn mode_refusal(&self, session: &str) -> Option<&'static str> {
        if !self
            .inner
            .lock()
            .unwrap()
            .sessions
            .iter()
            .any(|s| s.id == session)
        {
            return Some("unreachable");
        }
        if let Some(why) = self.phone_model_refusal(session) {
            return Some(why);
        }
        (!self.takes_a_command(session)).then_some("waiting")
    }

    /// The session's screen where the island reads it: a background job's
    /// as it paints it for whoever attaches, a terminal's as it shows it.
    fn screen_of(&self, session: &str) -> Option<Vec<String>> {
        if let Some(details) = self.background_of(session) {
            return background::screen(&details.job, details.config_home.as_deref())
                .map(|text| text.lines().map(str::to_owned).collect());
        }
        let (pid, located) = {
            let inner = self.inner.lock().unwrap();
            let current = inner.sessions.iter().find(|s| s.id == session)?;
            (current.pid, inner.hosts.get(&current.pid).cloned()?)
        };
        super::aider::screen_with_footer(pid as u32, &located)
    }

    fn footer_of(&self, session: &str) -> Option<crate::phone::control::Footer> {
        crate::phone::control::claude_mode(&self.screen_of(session)?)
    }

    /// Shift+Tab, alone, in the session.
    fn press_back_tab(&self, session: &str) -> bool {
        // After a stop still clearing the prompt it put back, as a reply waits.
        let keyboard = self.keyboard(session);
        let _turn = keyboard.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(details) = self.background_of(session) {
            return background::press(
                hosts::Key::BackTab.bytes().as_bytes(),
                &details.job,
                details.config_home.as_deref(),
            );
        }
        let located = {
            let inner = self.inner.lock().unwrap();
            inner
                .sessions
                .iter()
                .find(|s| s.id == session)
                .and_then(|s| Some((s.pid, inner.hosts.get(&s.pid).cloned()?)))
        };
        located.is_some_and(|(pid, located)| {
            hosts::press(pid as u32, &located, hosts::Key::BackTab).is_ok()
        })
    }

    /// Types `/plan` (never with words after it, which would send them as a
    /// prompt) and waits for Claude Code to say plan mode is on: its
    /// transcript, or its footer where the screen can be read.
    fn type_plan(&self, session: &str, cycles: bool) -> crate::phone::bridge::ModeSwitch {
        use crate::phone::bridge::ModeSwitch;
        use crate::phone::control::{self, Footer};
        use std::io::{Read, Seek, SeekFrom};
        if let Some(why) = self.mode_refusal(session) {
            return ModeSwitch::Refused(why);
        }
        if cycles && self.footer_of(session) == Some(Footer::Plan) {
            return ModeSwitch::Already;
        }
        let transcript = self.inner.lock().unwrap().transcripts.get(session).cloned();
        let offset = transcript
            .as_ref()
            .and_then(|t| std::fs::metadata(t).ok())
            .map_or(0, |m| m.len());
        if let Some(why) = self.reply_from(session, "/plan", &[], false) {
            return ModeSwitch::Refused(why);
        }
        let tail = |path: &std::path::Path| {
            let mut text = String::new();
            if let Ok(mut file) = std::fs::File::open(path)
                && file.seek(SeekFrom::Start(offset)).is_ok()
            {
                let _ = file.read_to_string(&mut text);
            }
            text
        };
        let started = std::time::Instant::now();
        while started.elapsed() < std::time::Duration::from_secs(6) {
            std::thread::sleep(std::time::Duration::from_millis(300));
            if let Some(on) = transcript
                .as_deref()
                .and_then(|path| control::plan_outcome(&tail(path)))
            {
                return if on {
                    ModeSwitch::Switched
                } else {
                    ModeSwitch::Unchanged
                };
            }
            if cycles && self.footer_of(session) == Some(Footer::Plan) {
                return ModeSwitch::Switched;
            }
        }
        ModeSwitch::Unchanged
    }

    /// Shift+Tab until Claude Code's footer shows the mode, as
    /// `control::drive` goes: the screen read before every press, and the
    /// session checked again right before it.
    fn cycle_mode(
        &self,
        session: &str,
        mode: crate::phone::control::Mode,
    ) -> crate::phone::bridge::ModeSwitch {
        crate::phone::control::drive(
            mode,
            || self.footer_of(session),
            || self.mode_refusal(session),
            || self.press_back_tab(session),
            || std::thread::sleep(std::time::Duration::from_millis(350)),
        )
    }

    /// /compact from the phone (#497): Claude Code gets `/compact` typed as
    /// the island's Compact types it; a Codex thread the island runs with no
    /// terminal compacts through its app server, once Codex says so. None
    /// once it began, else why not.
    pub(crate) fn phone_compact(&self, session: &str) -> Option<&'static str> {
        let Some(codex) = self.codex_owner(session) else {
            // A session waiting on the person says so; the rest as Compact goes.
            if self.phone_model_refusal(session) == Some("waiting") {
                return Some("waiting");
            }
            return self.compact(session, "");
        };
        if !codex.runs_alone(session) {
            return Some("unreachable");
        }
        let now = {
            let inner = self.inner.lock().unwrap();
            inner
                .sessions
                .iter()
                .find(|s| s.id == session)
                .map(|current| {
                    (
                        current.phase.is_active(),
                        current.phase.is_waiting() || current.permission.is_some(),
                    )
                })
        };
        codex_compact(
            now,
            || codex.compact(session),
            std::time::Duration::from_secs(8),
        )
    }

    /// Waits for Claude Code's answer to a typed `/model` or `/effort` in
    /// the session's transcript. Claude Code asks first ("Switch model?",
    /// "Change effort level?", its Yes picked) while its prompt cache is
    /// warm; Return takes that Yes only for its own dialog, never a
    /// permission, a request Openbar holds or a PreModelSwitch hook's
    /// question. A consent it asks with No picked is declined by Return,
    /// and the transcript then says it kept the model. None when nothing
    /// says in time, or there is no transcript to tell.
    fn await_switch(
        &self,
        session: &str,
        command: &str,
        expected: Option<&str>,
        transcript: Option<&std::path::Path>,
        offset: u64,
        hook_asks: bool,
    ) -> Option<background::model_switch::Outcome> {
        use std::io::{Read, Seek, SeekFrom};
        let transcript = transcript?;
        let pause = |ms| std::thread::sleep(std::time::Duration::from_millis(ms));
        let tail = || {
            let mut text = String::new();
            if let Ok(mut file) = std::fs::File::open(transcript)
                && file.seek(SeekFrom::Start(offset)).is_ok()
            {
                let _ = file.read_to_string(&mut text);
            }
            text
        };
        let job = self.background_of(session);
        let started = std::time::Instant::now();
        let mut confirmed = false;
        let mut looked = 0;
        while started.elapsed() < std::time::Duration::from_secs(8) {
            pause(250);
            if let Some(outcome) = background::model_switch::outcome(&tail(), command, expected) {
                return Some(outcome);
            }
            if confirmed {
                continue;
            }
            if let Some(details) = &job {
                // A background job's dialog isn't in the registry: its screen says.
                let elapsed = started.elapsed().as_secs_f64();
                if !((looked == 0 && elapsed > 1.0) || (looked == 1 && elapsed > 3.5)) {
                    continue;
                }
                looked += 1;
                if !hook_asks
                    && background::screen(&details.job, details.config_home.as_deref())
                        .is_some_and(|screen| background::model_switch::asks_to_switch(&screen))
                {
                    background::reply("", &[], &details.job, details.config_home.as_deref());
                    confirmed = true;
                }
                continue;
            }
            let (pid, located, shown, open_ask) = {
                let inner = self.inner.lock().unwrap();
                let current = inner.sessions.iter().find(|s| s.id == session)?;
                let open_ask = current.permission.is_some()
                    || inner.engine.permission(session).is_some()
                    || inner.pending.values().any(|p| p.session == session);
                (
                    current.pid,
                    inner.hosts.get(&current.pid).cloned(),
                    current.waiting_for.clone(),
                    open_ask,
                )
            };
            // The registry says it first; the island's own look, which reads
            // every account's registry, says it too a moment later.
            let recorded = self.registry_wait(pid);
            let waiting_for = recorded.or(shown);
            if let Some(located) = located
                && background::model_switch::confirms(waiting_for.as_deref(), open_ask, hook_asks)
            {
                let _ = if hosts::takes_keys(&located.host) {
                    hosts::press(pid as u32, &located, hosts::Key::Enter)
                } else {
                    hosts::deliver(pid as u32, &located, "", &[])
                };
                confirmed = true;
            }
        }
        None
    }

    /// Whether a typed command reaches the session now: nothing waits in
    /// it, as the island last looked and as its registry says right now.
    fn takes_a_command(&self, session: &str) -> bool {
        let pid = {
            let inner = self.inner.lock().unwrap();
            let Some(current) = inner.sessions.iter().find(|s| s.id == session) else {
                return false;
            };
            let asking = inner.engine.permission(session).is_some()
                || inner.pending.values().any(|p| p.session == session);
            if !models::can_reply(current) || asking {
                return false;
            }
            current.pid
        };
        self.background_of(session).is_some() || self.registry_wait(pid).is_none()
    }

    /// What the session's registry record waits for, read as it is now
    /// from every registry folder this computer's accounts keep.
    fn registry_wait(&self, pid: i32) -> Option<String> {
        let home = hooks::installer::home_dir()?;
        registry_files(&home)
            .into_iter()
            .filter(|file| registry::pid_of_file(&file.name) == Some(pid))
            .filter_map(|file| registry::record(file.data.as_deref()?, pid_domains()))
            .find(|record| {
                record.pid == pid && record.status == Some(models::RegistryStatus::Waiting)
            })
            .and_then(|record| record.waiting_for)
    }

    fn answer_inspected(
        &self,
        session: &str,
        request: &str,
        decision: Decision,
        revision: Option<&str>,
        token: Option<&str>,
        origin: Origin,
    ) -> bool {
        {
            let mut inner = self.inner.lock().unwrap();
            if inner.hook_agents.owns(session) {
                let Some(p) = inner
                    .hook_agents
                    .entry(session)
                    .and_then(|e| e.permission.as_ref())
                else {
                    return false;
                };
                if p.request_id != request
                    || (!matches!(decision, Decision::Deny | Decision::Answer(_))
                        && !inner
                            .inspection
                            .allows_from(session, p, revision, token, origin))
                {
                    return false;
                }
                // Hermes's classic prompt takes Return for the Allow once it
                // has picked and arrows down to Deny; anything else (a
                // question, its Ink UI, its app, a terminal that takes no
                // keys) goes through Hermes's gateway (#244).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Hermes)
                    .cloned()
                {
                    let keys = hook_agents::hermes_takes_keys(entry.client.as_deref())
                        .then(|| hermes_keys(&decision, p))
                        .flatten();
                    let located = inner.hosts.get(&entry.pid).cloned();
                    if let (Some(keys), Some(located)) =
                        (keys, located.filter(|l| hosts::takes_keys(&l.host)))
                    {
                        drop(inner);
                        if hosts::press_all(entry.pid as u32, &located, &keys).is_err() {
                            return false;
                        }
                    } else {
                        let Some(answer) = super::hermes::gateway::answer(&decision, p) else {
                            return false;
                        };
                        let Some(hermes) = crate::agent_usage::agent_executable("hermes") else {
                            return false;
                        };
                        drop(inner);
                        if !super::hermes::gateway::send(
                            &answer,
                            &entry.session_id,
                            &hermes,
                            std::time::Duration::from_secs(8),
                        ) {
                            crate::diagnostics::log::info(
                                "sessions",
                                "hermes: the gateway took no answer",
                            );
                            return false;
                        }
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Qwen Code's own dialog takes a question's or a plan's
                // answer, as keys where its terminal takes them (#239).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Qwen)
                    .cloned()
                    && (entry.in_dialog || super::qwen::answered_by_keys(p))
                {
                    let Some(steps) = super::qwen::keys(&decision, p, entry.in_dialog) else {
                        return false;
                    };
                    let Some(located) = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host))
                    else {
                        return false;
                    };
                    drop(inner);
                    if press_qwen(entry.pid as u32, &located, &steps).is_err() {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Cline's CLI takes keys in its terminal: Return for Approve, `n`
                // for Deny, a question's number. Where they can't be pressed, an
                // approval goes through Cline's hub. Its store tells when it moves
                // on; its extension asks only in its own panel (#241).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Cline)
                    .cloned()
                {
                    if entry.client.as_deref() == Some(super::cline::EXTENSION_CLIENT) {
                        return false;
                    }
                    let located = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host));
                    let asked = p.clone();
                    drop(inner);
                    let answered = if let (Some(located), Some(keys)) =
                        (located, super::cline::keys(&decision, &asked))
                    {
                        press_droid(entry.pid as u32, &located, &keys.keys).is_ok()
                            && keys.typed.is_none_or(|text| {
                                std::thread::sleep(Duration::from_millis(200));
                                // The answer row reads keys, not a paste, in a Windows console.
                                #[cfg(windows)]
                                let typed =
                                    hosts::deliver_codex(entry.pid as u32, &located, &text, &[]);
                                #[cfg(not(windows))]
                                let typed = hosts::deliver(entry.pid as u32, &located, &text, &[]);
                                typed.is_ok()
                            })
                    } else {
                        let approved = match decision {
                            Decision::Allow => true,
                            Decision::Deny => false,
                            _ => return false,
                        };
                        entry.client.as_deref() == Some(super::cline::HUB_CLIENT)
                            && !asked.asks_questions()
                            && hooks::installer::home_dir()
                                .and_then(|home| super::cline::hub(&home))
                                .is_some_and(|hub| {
                                    super::cline::hub::approve(
                                        approved,
                                        &entry.session_id,
                                        request,
                                        &hub,
                                        Duration::from_secs(5),
                                    )
                                })
                    };
                    if !answered {
                        return false;
                    }
                    // Cline's store tells when it moved on: a card whose keys
                    // didn't take stays to be answered again.
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Goose's CLI dialog takes Return for Allow, picked first, and
                // arrows down to Always Allow and Deny; its store tells when it
                // moved on, so a card whose keys didn't take stays. Its app and
                // editors ask in their own windows (#313).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Goose)
                    .cloned()
                {
                    if entry.client.as_deref() != Some(super::goose::CLI_CLIENT) {
                        return false;
                    }
                    let located = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host));
                    let (Some(located), Some(keys)) = (located, super::goose::keys(&decision, p))
                    else {
                        return false;
                    };
                    drop(inner);
                    if press_droid(entry.pid as u32, &located, &keys).is_err() {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Aider's question takes its letter and Return in its terminal,
                // once its screen, read again just before, still shows it: one
                // answered there meanwhile, or another, is never answered blind (#314).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Aider)
                    .cloned()
                {
                    let Some(located) = inner.hosts.get(&entry.pid).cloned().filter(|l| {
                        hosts::takes_keys(&l.host) && super::aider::reads_screen(&l.host)
                    }) else {
                        return false;
                    };
                    let Some((asked_id, asked)) = inner.aider.asked(&entry.session_id) else {
                        return false;
                    };
                    let Some(keys) = super::aider::keys(&decision, p) else {
                        return false;
                    };
                    if asked_id != request {
                        return false;
                    }
                    drop(inner);
                    let still = super::aider::screen(entry.pid as u32, &located)
                        .and_then(|lines| super::aider::question_on_screen(&lines))
                        .is_some_and(|shown| super::aider::same(&shown, &asked));
                    if !still {
                        crate::diagnostics::log::info(
                            "sessions",
                            "aider: the question on screen isn't the card's",
                        );
                        let mut inner = self.inner.lock().unwrap();
                        inner.aider.look_again(&entry.session_id);
                        return false;
                    }
                    if press_droid(entry.pid as u32, &located, &keys).is_err() {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    inner.hook_agents.acknowledge(session, t);
                    inner.aider.look_again(&entry.session_id);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Kimi Code's server takes the answer for `kimi web` and its
                // app; its terminal UI takes a choice's number; its VS Code
                // extension asks in its own panel. Its hooks tell when it
                // moves on (#240).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Kimi)
                    .cloned()
                {
                    if entry.client.as_deref() == Some(super::kimi::VSCODE_CLIENT) {
                        return false;
                    }
                    let asked = p.clone();
                    let located = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host));
                    drop(inner);
                    let kimi = hooks::installer::home_dir().map(|home| super::kimi::folder(&home));
                    let server = kimi.as_deref().and_then(|k| {
                        super::kimi::server(entry.pid.max(0) as u32, entry.client.as_deref(), k)
                    });
                    let answered = match (server, kimi) {
                        (Some(server), Some(kimi)) => {
                            super::kimi::token(&kimi).is_some_and(|token| {
                                super::kimi::answer(
                                    &decision,
                                    &asked,
                                    &entry.session_id,
                                    &server,
                                    &token,
                                )
                            })
                        }
                        _ => {
                            entry.client.as_deref() != Some(super::kimi::KAP_CLIENT)
                                && match (located, super::kimi::keys(&decision, &asked)) {
                                    (Some(located), Some(keys)) => {
                                        press_droid(entry.pid as u32, &located, &keys).is_ok()
                                    }
                                    _ => false,
                                }
                        }
                    };
                    if !answered {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // MiniMax's own dialog: a question's or a plan's, or a tool's
                // the island let go, answered by keys where its terminal takes them (#320).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Minimax)
                    .cloned()
                    && (entry.in_dialog || super::minimax::answered_by_keys(p))
                {
                    let Some(steps) = super::minimax::keys(&decision, p, entry.in_dialog) else {
                        return false;
                    };
                    let Some(located) = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host))
                    else {
                        return false;
                    };
                    let dialog = super::minimax::waits_after_stop(Some(p));
                    drop(inner);
                    if press_qwen(entry.pid as u32, &located, &steps).is_err() {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    // A question or plan closed unanswered runs no hook: its turn ended with the `Stop` before.
                    if matches!(decision, Decision::Deny) && dialog {
                        inner.minimax_waits.remove(session);
                        inner.hook_agents.ingest(
                            hook_agents::AgentEvent {
                                provider: models::Provider::Minimax,
                                session_id: entry.session_id.clone(),
                                pid: entry.pid,
                                cwd: Some(entry.cwd.clone()),
                                date: t,
                                kind: hook_agents::Kind::Stopped {
                                    last_text: None,
                                    failed: false,
                                },
                            },
                            t,
                        );
                    }
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // CodeBuddy Code's own dialog: a question's or a plan's, or a
                // tool's the island let go, answered by keys where its
                // terminal takes them (#319).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Codebuddy)
                    .cloned()
                    && (entry.in_dialog || super::codebuddy::answered_by_keys(p))
                {
                    let Some(steps) = super::codebuddy::keys(&decision, p, entry.in_dialog) else {
                        return false;
                    };
                    let Some(located) = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host))
                    else {
                        return false;
                    };
                    drop(inner);
                    if press_qwen(entry.pid as u32, &located, &steps).is_err() {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    // A no in its dialog ends the turn, and CodeBuddy runs no hook for that.
                    if matches!(decision, Decision::Deny) {
                        inner.hook_agents.ingest(
                            hook_agents::AgentEvent {
                                provider: models::Provider::Codebuddy,
                                session_id: entry.session_id.clone(),
                                pid: entry.pid,
                                cwd: Some(entry.cwd.clone()),
                                date: t,
                                kind: hook_agents::Kind::Stopped {
                                    last_text: None,
                                    failed: false,
                                },
                            },
                            t,
                        );
                    }
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Kiro CLI's own dialog, once the island let its hook go:
                // Return allows, Down and Return deny (#238).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Kiro && e.in_dialog)
                    .cloned()
                {
                    let Some(keys) = super::kiro::keys(&decision) else {
                        return false;
                    };
                    let Some(located) = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host))
                    else {
                        return false;
                    };
                    drop(inner);
                    if press_droid(entry.pid as u32, &located, &keys).is_err() {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Droid's prompts take keys: Return for its yes, arrows to its
                // no, numbers for questions and specs; its hooks tell when it
                // moves on (#242).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Droid)
                    .cloned()
                {
                    let Some(keys) = super::droid::keys(&decision, p) else {
                        return false;
                    };
                    let Some(located) = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host))
                    else {
                        return false;
                    };
                    drop(inner);
                    if press_droid(entry.pid as u32, &located, &keys).is_err() {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Gemini CLI's and Copilot CLI's dialogs take a choice's number
                // and Escape; whichever of the island and the terminal answers
                // first wins: the tool running, or the session's log, tells the
                // island it moved on (#417).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| {
                        matches!(
                            e.provider,
                            models::Provider::Gemini | models::Provider::Copilot
                        )
                    })
                    .cloned()
                {
                    let name = entry.provider.key();
                    let refuse = |why: &str| {
                        crate::diagnostics::log::info(
                            "sessions",
                            &format!("{name}: its dialog took no keys ({why})"),
                        );
                        false
                    };
                    if !entry.answerable() {
                        return refuse("not answerable here");
                    }
                    if inner.pressing.contains(request) {
                        return refuse("its keys are being pressed already");
                    }
                    let Some(keys) = super::terminal_approvals::keys(&decision, p) else {
                        return refuse("no keys for this answer");
                    };
                    let subject = p
                        .content
                        .as_ref()
                        .map_or_else(|| p.detail.clone(), |c| c.full.to_string());
                    let Some(located) = inner
                        .hosts
                        .get(&entry.pid)
                        .cloned()
                        .filter(|l| hosts::takes_keys(&l.host))
                    else {
                        return refuse("its terminal takes no keys");
                    };
                    // The terminal may have answered meanwhile: its log says so
                    // before any key goes to a dialog that is gone.
                    if let Some(ask) = inner
                        .terminal_asks
                        .get(session)
                        .filter(|a| {
                            a.request == request
                                && (entry.provider == models::Provider::Gemini
                                    || a.log.copilot.is_some())
                        })
                        .cloned()
                        && super::terminal_approvals::settled(
                            entry.provider,
                            &super::terminal_approvals::tail(&ask.log.path, 64 * 1024),
                            ask.since,
                            ask.log.copilot.as_deref(),
                        )
                        .is_some()
                    {
                        let t = now();
                        settle_terminal_asks(&mut inner, t);
                        self.publish(&mut inner, t);
                        return refuse("answered in the terminal");
                    }
                    inner.pressing.insert(request.to_owned());
                    drop(inner);
                    // Where its screen can be read, the dialog must still be up,
                    // with Always where pressed.
                    let always = matches!(decision, Decision::AllowAlways);
                    let shown = super::aider::reads_screen(&located.host)
                        .then(|| super::aider::screen(entry.pid as u32, &located))
                        .flatten()
                        .and_then(|lines| {
                            super::terminal_approvals::dialog_shows(
                                entry.provider,
                                always,
                                &lines,
                                &subject,
                                &entry.cwd,
                            )
                        });
                    let pressed = hosts::process::is_running(entry.pid as u32)
                        && shown != Some(false)
                        && hosts::press_all(entry.pid as u32, &located, &keys).is_ok();
                    let mut inner = self.inner.lock().unwrap();
                    inner.pressing.remove(request);
                    if !pressed {
                        return refuse(&format!("on screen: {shown:?}"));
                    }
                    let t = now();
                    // A newer request that came meanwhile keeps its card.
                    if inner
                        .hook_agents
                        .entry(session)
                        .and_then(|e| e.permission.as_ref())
                        .is_none_or(|p| p.request_id != request)
                    {
                        return true;
                    }
                    inner.hook_agents.resolve(session, request);
                    if inner
                        .terminal_asks
                        .get(session)
                        .is_some_and(|a| a.request == request)
                    {
                        inner.terminal_asks.remove(session);
                    }
                    // Escape there ends the turn, and no hook says so.
                    if matches!(decision, Decision::Deny) {
                        inner.hook_agents.ingest(
                            hook_agents::AgentEvent {
                                provider: entry.provider,
                                session_id: entry.session_id.clone(),
                                pid: entry.pid,
                                cwd: Some(entry.cwd.clone()),
                                date: t,
                                kind: hook_agents::Kind::Stopped {
                                    last_text: None,
                                    failed: false,
                                },
                            },
                            t,
                        );
                    }
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // Grok's prompt takes Return for the yes it has picked and
                // Ctrl-C for no, its question card a choice's number (#602);
                // its hooks tell when it moves on (#243).
                if let Some(entry) = inner
                    .hook_agents
                    .entry(session)
                    .filter(|e| e.provider == models::Provider::Grok)
                    .cloned()
                {
                    let Some(located) = inner.hosts.get(&entry.pid).cloned() else {
                        return false;
                    };
                    let pid = entry.pid as u32;
                    let pressed = if p.asks_questions() {
                        let steps = super::grok::question_keys(&decision, &p.questions);
                        drop(inner);
                        steps.is_some_and(|steps| press_qwen(pid, &located, &steps).is_ok())
                    } else {
                        let keys = grok_keys(&decision);
                        drop(inner);
                        keys.is_some_and(|keys| hosts::press_all(pid, &located, &keys).is_ok())
                    };
                    if !pressed {
                        return false;
                    }
                    let mut inner = self.inner.lock().unwrap();
                    let t = now();
                    inner.hook_agents.resolve(session, request);
                    inner.hook_agents.acknowledge(session, t);
                    self.publish(&mut inner, t);
                    return true;
                }
                // OpenCode's plugin and ZCode's hook wait for the answer; the other agents ask in their own terminal.
                if !matches!(decision, Decision::Deny)
                    && inner
                        .agent_pending
                        .get(request)
                        .is_none_or(|p| now() - p.since > HOOK_PATIENCE)
                {
                    return false;
                }
                let provider = inner.hook_agents.entry(session).map(|e| e.provider);
                let vibe = provider == Some(models::Provider::Vibe);
                let qoder = provider == Some(models::Provider::Qoder);
                // Qoder's hook answers as ZCode's does, racing its own dialog (#318).
                let zcode = provider == Some(models::Provider::Zcode) || qoder;
                let qwen = provider == Some(models::Provider::Qwen);
                let kiro = provider == Some(models::Provider::Kiro);
                let codebuddy = provider == Some(models::Provider::Codebuddy);
                let minimax = provider == Some(models::Provider::Minimax);
                let traecli = provider == Some(models::Provider::Traecli);
                let deepseek = provider == Some(models::Provider::Deepseek);
                let commandcode = provider == Some(models::Provider::Commandcode);
                let mimo = provider == Some(models::Provider::Mimo);
                let ohmypi = provider == Some(models::Provider::Ohmypi);
                let kilo = provider == Some(models::Provider::Kilo);
                if vibe || zcode || deepseek || commandcode || mimo || ohmypi || kilo {
                    // A question is answered or skipped, never allowed; answers go only to a question.
                    let asks = p.asks_questions();
                    match &decision {
                        Decision::Allow | Decision::AllowAlways | Decision::ApprovePlan(_)
                            if asks =>
                        {
                            return false;
                        }
                        Decision::Answer(_) if !asks => return false,
                        _ => {}
                    }
                }
                let questions = || {
                    inner
                        .hook_agents
                        .entry(session)
                        .and_then(|e| e.permission.as_ref())
                        .map(|p| p.questions.clone())
                        .unwrap_or_default()
                };
                let reply = if vibe {
                    hook_agents::vibe_reply(&decision, &questions())
                } else if deepseek {
                    super::deepseek::reply(&decision, &questions())
                } else if commandcode {
                    super::commandcode::reply(&decision, &questions())
                } else if mimo {
                    super::mimo::reply(&decision, &questions())
                } else if kilo {
                    super::kilo::reply(&decision, &questions())
                } else if ohmypi {
                    super::ohmypi::reply(&decision, &questions())
                } else if qoder {
                    let pending = inner.agent_pending.get(request);
                    super::qoder::reply(
                        &decision,
                        pending.and_then(|p| p.input.as_ref()),
                        pending.and_then(|p| p.suggestions.as_ref()),
                        p.tool == super::qoder::PLAN_TOOL,
                    )
                } else if zcode {
                    let input = inner
                        .agent_pending
                        .get(request)
                        .and_then(|p| p.input.clone());
                    hook_agents::zcode_reply(&decision, input.as_ref())
                } else if qwen {
                    super::qwen::reply(&decision)
                } else if kiro {
                    super::kiro::reply(&decision)
                } else if codebuddy {
                    super::codebuddy::reply(&decision)
                } else if minimax {
                    super::minimax::reply(&decision)
                } else if traecli {
                    super::trae::reply(&decision)
                } else {
                    hook_agents::opencode_reply(&decision)
                };
                let Some(reply) = reply else {
                    return false;
                };
                let Some(pending) = inner
                    .agent_pending
                    .remove(request)
                    .filter(|p| p.session == session)
                else {
                    return false;
                };
                let sent = pending.connection.reply(&reply).is_ok();
                let t = now();
                inner.hook_agents.resolve(session, request);
                inner.hook_agents.acknowledge(session, t);
                self.publish(&mut inner, t);
                return sent;
            }
        }
        if let Some(codex) = self.codex_owner(session) {
            let answer = match decision {
                Decision::Allow | Decision::ApprovePlan(_) => CodexAnswer::Allow,
                Decision::AllowAlways => CodexAnswer::AllowForSession,
                Decision::Deny => CodexAnswer::Deny,
                Decision::Answer(map) => CodexAnswer::Questions(map.into_iter().collect()),
            };
            let ok = codex.answer_inspected(session, request, answer, revision, token, origin);
            if ok {
                codex.acknowledge(session, now());
            }
            let mut inner = self.inner.lock().unwrap();
            let t = now();
            self.publish(&mut inner, t);
            return ok;
        }
        let mut inner = self.inner.lock().unwrap();
        // Any ask the session holds, not only the first: the queue answers
        // them in any order (#269).
        let Some(p) = inner.engine.permission_by_id(session, request) else {
            return false;
        };
        if p.request_id != request
            || (!matches!(decision, Decision::Deny | Decision::Answer(_))
                && !inner
                    .inspection
                    .allows_from(session, p, revision, token, origin))
        {
            return false;
        }
        let asks = inner
            .engine
            .permission_by_id(session, request)
            .is_some_and(|p| !p.questions.is_empty());
        let fits = match &decision {
            Decision::Answer(_) => asks,
            Decision::Allow | Decision::AllowAlways | Decision::ApprovePlan(_) => !asks,
            Decision::Deny => true,
        };
        if !matches!(decision, Decision::Deny)
            && inner
                .pending
                .get(request)
                .is_none_or(|p| now() - p.since > HOOK_PATIENCE)
        {
            return false;
        }
        if !fits || !inner.engine.holds(request, session) {
            return false;
        }
        // A mode goes only to a plan that offers it.
        if let Decision::ApprovePlan(mode) = &decision {
            let offered = inner
                .pending
                .get(request)
                .is_some_and(|p| p.approval_input.is_some() && p.plan_modes.contains(mode));
            if !offered {
                return false;
            }
        }
        let Some(pending) = inner.pending.remove(request) else {
            return false;
        };
        // A plain approval of a plan, from a shortcut or the list, picks the
        // mode the card puts first.
        let decision = match decision {
            Decision::Allow | Decision::AllowAlways if pending.approval_input.is_some() => pending
                .plan_modes
                .first()
                .map_or(decision, |first| Decision::ApprovePlan(*first)),
            other => other,
        };
        let body = hook_message::reply_from(
            &decision,
            pending.suggestions.as_ref(),
            pending.question_input.as_ref(),
            pending.approval_input.as_ref(),
            origin,
        );
        let sent = !body.is_empty() && pending.connection.reply(&body).is_ok();
        inner.engine.resolve_permission(request);
        let t = now();
        inner.engine.acknowledge(session, t);
        self.publish(&mut inner, t);
        sent
    }

    fn acknowledge(&self, session: &str) {
        let mut inner = self.inner.lock().unwrap();
        let t = now();
        for codex in self.codex_clients() {
            codex.acknowledge(session, t);
        }
        inner.hook_agents.acknowledge(session, t);
        inner.cowork.acknowledge(session, t);
        inner.engine.acknowledge(session, t);
        self.publish(&mut inner, t);
    }

    /// Folders the person muted or hid changed in Settings (#310).
    pub fn set_quiet_folders(&self, rules: Vec<super::quiet::Rule>) {
        if super::quiet::set_rules(rules) {
            let mut inner = self.inner.lock().unwrap();
            self.publish(&mut inner, now());
            release_hidden(&mut inner);
        }
    }

    /// Mutes or hides one session, or lets it be heard again (#310).
    fn set_quiet(&self, session: &str, mode: Option<super::quiet::Mode>) {
        let mut inner = self.inner.lock().unwrap();
        inner.quiet_marks.set(session, mode);
        self.publish(&mut inner, now());
        release_hidden(&mut inner);
    }

    pub fn set_previews(&self, on: bool) {
        let mut inner = self.inner.lock().unwrap();
        // Turning previews on re-reads every transcript: only when it changes.
        if inner.engine.policy().previews == on {
            return;
        }
        inner.engine.set_policy(ContentPolicy { previews: on });
        if !on {
            inner.hook_agents.purge_content();
            inner.cline.forget_content();
            inner.goose.forget_content();
            inner.cowork.purge_content();
            for row in &mut inner.cowork_rows {
                row.title = None;
                row.last_text = None;
                row.chat.clear();
                row.name = row.project.clone();
            }
        }
        if on {
            // Read everything again to fill in what was skipped.
            inner.tails.clear();
            inner.metas_read.clear();
            inner.task_stamps.clear();
            inner.team_stamps.clear();
            inner.remote.tails.clear();
            for link in inner.remote.links.values() {
                link.reread_transcripts();
            }
        }
        let t = now();
        self.publish(&mut inner, t);
    }

    /// Never types while the session waits on a prompt: the registry is read
    /// again right before, as a dialog may be open before it says so. A
    /// dialog that opened while the words went in is said as it is ("asked"):
    /// the island empties its reply field, as the words sit in the prompt.
    fn reply(&self, session: &str, text: &str, images: &[String]) -> Option<&'static str> {
        self.reply_from(session, text, images, false)
    }

    /// `reply`, with the hint about pictures when `phone` (#497): Codex's
    /// server takes it with the words, for a thread the island runs with no
    /// terminal. Where it went and how it ended goes in the diagnostics log,
    /// never its words.
    fn reply_from(
        &self,
        session: &str,
        text: &str,
        images: &[String],
        phone: bool,
    ) -> Option<&'static str> {
        let refusal = self.deliver_reply(session, text, images, phone);
        let route = self.reply_route(session);
        crate::diagnostics::log::info("sessions", &reply_log_line(&route, refusal));
        refusal
    }

    /// The kind of host a session's replies go to, for the diagnostics log:
    /// "remote" for one on another host, "none" when none is known.
    fn reply_route(&self, session: &str) -> String {
        let inner = self.inner.lock().unwrap();
        let Some(current) = inner.sessions.iter().find(|s| s.id == session) else {
            return "none".into();
        };
        if current.remote.is_some() {
            return "remote".into();
        }
        inner
            .hosts
            .get(&current.pid)
            .map(|located| host_route(&located.host))
            .unwrap_or_else(|| "none".into())
    }

    fn deliver_reply(
        &self,
        session: &str,
        text: &str,
        images: &[String],
        phone: bool,
    ) -> Option<&'static str> {
        // After a stop still clearing the prompt it put back, never into it.
        let keyboard = self.keyboard(session);
        let _turn = keyboard.lock().unwrap_or_else(|e| e.into_inner());
        // A WSL distribution opens this computer's pictures by its own paths (#657).
        let inside = match self.pictures_in_wsl(session, images) {
            Some(Ok(inside)) => Some(inside),
            Some(Err(refusal)) => return Some(refusal),
            None => None,
        };
        let images = inside.as_deref().unwrap_or(images);
        // A host's Codex takes replies through its own server too, before
        // the host's tmux is looked at.
        if let Some(codex) = self.codex_owner(session) {
            // Codex takes replies through its own server: no terminal typing, no Esc risk.
            let request = self.request_for(text);
            let hint: Vec<&str> = phone
                .then_some(super::phone_hint::HINT)
                .into_iter()
                .chain(request)
                .collect();
            let hint = (!hint.is_empty()).then(|| hint.join("\n\n"));
            if codex.reply_with(session, text, images, hint.as_deref()) {
                self.acknowledge(session);
                return None;
            }
            let inner = self.inner.lock().unwrap();
            return Some(codex_refusal(&inner.sessions, session));
        }
        // A host can't open this computer's files: said, never left behind.
        if !images.is_empty() && inside.is_none() && self.on_another_host(session) {
            return Some("unreachable");
        }
        if let Some(refusal) = self.reply_remote(session, text, images) {
            return refusal;
        }
        #[cfg(any(windows, target_os = "linux"))]
        {
            let pid = self
                .inner
                .lock()
                .unwrap()
                .local_codex
                .iter()
                .find(|s| s.id == session)
                .map(|s| s.pid);
            if let Some(pid) = pid {
                // Re-read the rollout and process just before typing. A turn may
                // have started since the last published snapshot.
                let current = super::codex::local::discover()
                    .into_iter()
                    .find(|s| s.id == session && s.pid == pid);
                let Some(current) = current else {
                    return Some("unreachable");
                };
                if !current.chat
                    && super::codex::local::as_session(&current, ContentPolicy::default()).phase
                        != models::SessionPhase::Idle
                {
                    return Some("waiting");
                }
                let Some(located) = hosts::locate(pid) else {
                    return Some("unreachable");
                };
                if !hosts::types_codex(&located.host) {
                    return Some("unreachable");
                }
                return match hosts::deliver_codex(pid, &located, text, images) {
                    Ok(()) => {
                        self.acknowledge(session);
                        None
                    }
                    Err(error) => Some(error.code()),
                };
            }
        }
        if let Some(refusal) = self.reply_to_agent(session, text, images) {
            return refusal;
        }
        let job = self.background_of(session);
        let (pid, located) = {
            let inner = self.inner.lock().unwrap();
            let Some(current) = inner.sessions.iter().find(|s| s.id == session) else {
                return Some("unreachable");
            };
            if !models::can_reply(current) {
                return Some(
                    if current.phase.is_waiting() || current.waiting_for.is_some() {
                        "waiting"
                    } else {
                        "unreachable"
                    },
                );
            }
            let asking = inner.engine.permission(session).is_some()
                || inner.pending.values().any(|p| p.session == session);
            if asking {
                return Some("waiting");
            }
            let located = inner.hosts.get(&current.pid).cloned();
            if job.is_none() && located.is_none() {
                return Some("unreachable");
            }
            (current.pid, located)
        };
        if let Some(home) = hooks::installer::home_dir() {
            let files = registry_files(&home);
            let fresh = registry::scan(&files, pid_domains(), process_start);
            match fresh.records.iter().find(|r| r.pid == pid) {
                Some(r) if r.session_id != session => return Some("unreachable"),
                Some(r) if r.status == Some(models::RegistryStatus::Waiting) => {
                    return Some("waiting");
                }
                _ => {}
            }
        }
        if let Some(details) = job {
            // Through `claude attach`, which counts as the person's own typing.
            if background::reply(text, images, &details.job, details.config_home.as_deref()) {
                self.acknowledge(session);
                return None;
            }
            return Some("unreachable");
        }
        let Some(located) = located else {
            return Some("unreachable");
        };
        // Some terminals are typed into by raising their window, so the
        // keyboard goes back to the one the island took it from (#326).
        #[cfg(target_os = "linux")]
        crate::linux::alacritty::remember_previous(crate::island::previous_foreground(&self.app));
        // A dialog can open while the words go in: looked at again right
        // before the Return, which would answer it for a Yes (#497).
        let before_return = || {
            let asking = {
                let inner = self.inner.lock().unwrap();
                inner.engine.permission(session).is_some()
                    || inner.pending.values().any(|p| p.session == session)
            };
            let record = hooks::installer::home_dir().and_then(|home| {
                registry::scan(&registry_files(&home), pid_domains(), process_start)
                    .records
                    .into_iter()
                    .find(|r| r.pid == pid)
                    .map(|r| {
                        let waiting = r.status == Some(models::RegistryStatus::Waiting);
                        (r.session_id, waiting)
                    })
            });
            return_refusal(
                asking,
                record.as_ref().map(|(id, waiting)| (id.as_str(), *waiting)),
                session,
            )
        };
        let delivered = hosts::deliver_checked(pid as u32, &located, text, images, &before_return);
        // Only those give that window the keyboard back; for any other
        // terminal it is forgotten here, so it never outlives the reply.
        #[cfg(target_os = "linux")]
        crate::linux::alacritty::forget_previous();
        match delivered {
            Ok(()) => {
                self.acknowledge(session);
                None
            }
            // Nothing was typed into a tab that couldn't be told apart, and the island says why (#325).
            Err(error) => Some(error.code()),
        }
    }

    fn on_another_host(&self, session: &str) -> bool {
        let inner = self.inner.lock().unwrap();
        inner
            .sessions
            .iter()
            .any(|s| s.id == session && s.remote.is_some())
    }

    /// Interrupts the session's turn with Escape, the way Claude Code's own
    /// key does; the session stays alive and waits for the next prompt (#309).
    /// None when it was sent, else why not.
    fn stop(&self, session: &str) -> Option<&'static str> {
        let keyboard = self.keyboard(session);
        let _turn = keyboard.lock().unwrap_or_else(|e| e.into_inner());
        let (pid, located, restored, transcript) = {
            let inner = self.inner.lock().unwrap();
            let Some(current) = inner.sessions.iter().find(|s| s.id == session) else {
                return Some("unreachable");
            };
            match stop_target(&inner, current) {
                Ok((pid, located)) => (
                    pid,
                    located,
                    inner.engine.unanswered_prompt(session),
                    inner.transcripts.get(session).cloned(),
                ),
                Err(why) => return Some(why),
            }
        };
        // Where its transcript ends now: what Claude Code writes after the
        // stop tells how it took it.
        let written = transcript
            .as_deref()
            .and_then(|p| std::fs::metadata(p).ok())
            .map(|m| m.len());
        // A dialog the registry already knows of is never answered with Escape.
        if let Some(home) = hooks::installer::home_dir() {
            let files = registry_files(&home);
            let fresh = registry::scan(&files, pid_domains(), process_start);
            match fresh.records.iter().find(|r| r.pid == pid) {
                Some(r) if r.session_id != session => return Some("unreachable"),
                Some(r) if r.status == Some(models::RegistryStatus::Waiting) => {
                    return Some("waiting");
                }
                _ => {}
            }
        }
        // A chat of Orca's has no terminal: Orca stops its turn, and nothing
        // is put back in a prompt (#630).
        let chat = hosts::stop_chat(&located);
        let restored = restored.filter(|_| chat.is_none());
        let stopped =
            chat.unwrap_or_else(|| hosts::press(pid as u32, &located, hosts::Key::Escape));
        match stopped {
            Ok(()) => {
                // Stopped before the model answered, the prompt goes back to
                // the input: cleared once Claude Code rests, before anything
                // else is typed there.
                if let Some(prompt) = restored
                    && rests(pid, session)
                    && !interrupted(&written_since(transcript.as_deref(), written))
                {
                    std::thread::sleep(std::time::Duration::from_millis(300));
                    let _ = hosts::press_times(
                        pid as u32,
                        &located,
                        hosts::Key::ClearRow,
                        clear_restored(&prompt),
                    );
                }
                let t = now();
                let mut inner = self.inner.lock().unwrap();
                inner.stopped.insert(session.to_owned(), t);
                self.publish(&mut inner, t);
                None
            }
            Err(_) => Some("unreachable"),
        }
    }

    /// Types `/compact`, with the person's instructions after it, into a
    /// Claude Code session that isn't working: a reply, with the same rules.
    fn compact(&self, session: &str, instructions: &str) -> Option<&'static str> {
        {
            let inner = self.inner.lock().unwrap();
            let Some(current) = inner.sessions.iter().find(|s| s.id == session) else {
                return Some("unreachable");
            };
            if let Err(why) = compact_target(&inner, current) {
                return Some(why);
            }
        }
        let instructions = instructions
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ");
        let text = if instructions.is_empty() {
            "/compact".to_owned()
        } else {
            format!("/compact {instructions}")
        };
        self.reply(session, &text, &[])
    }

    /// A reply to OpenCode or Pi goes to its listening plugin; one to Gemini
    /// CLI, Copilot CLI, `cursor-agent`, Mistral Vibe or Devin CLI is typed
    /// into its terminal and sent by
    /// a return of its own a moment later, as their prompts take a return
    /// that comes with a paste as a line break. They take only words, so
    /// pictures go as their files' paths (#655). None when the session is
    /// not one of theirs.
    fn reply_to_agent(
        &self,
        session: &str,
        text: &str,
        images: &[String],
    ) -> Option<Option<&'static str>> {
        let text = &with_picture_paths(text, images);
        super::attachments::keep_longer(images);
        let mut inner = self.inner.lock().unwrap();
        let entry = inner.hook_agents.entry(session)?.clone();
        let current = inner.sessions.iter().find(|s| s.id == session)?.clone();
        if !models::can_reply(&current) {
            return Some(Some(
                if current.phase.is_waiting() || current.waiting_for.is_some() {
                    "waiting"
                } else {
                    "unreachable"
                },
            ));
        }
        // A session Cline's hub runs takes the reply there, queued after the
        // turn under way; the CLI shows it as typed (#241).
        if entry.provider == models::Provider::Cline
            && entry.client.as_deref() == Some(super::cline::HUB_CLIENT)
        {
            drop(inner);
            let sent = hooks::installer::home_dir()
                .and_then(|home| super::cline::hub(&home))
                .is_some_and(|hub| {
                    super::cline::hub::send(text, &entry.session_id, &hub, Duration::from_secs(5))
                });
            if sent {
                self.acknowledge(session);
            }
            return Some((!sent).then_some("unreachable"));
        }
        // Kimi Code's server takes the reply for `kimi web` and its app,
        // queued after the turn under way; its VS Code extension only in its
        // own panel (#240).
        if entry.provider == models::Provider::Kimi {
            if entry.client.as_deref() == Some(super::kimi::VSCODE_CLIENT) {
                return Some(Some("unreachable"));
            }
            let kimi = hooks::installer::home_dir().map(|home| super::kimi::folder(&home));
            if let Some(kimi) = kimi
                && let Some(server) =
                    super::kimi::server(entry.pid.max(0) as u32, entry.client.as_deref(), &kimi)
            {
                drop(inner);
                let sent = super::kimi::token(&kimi).is_some_and(|token| {
                    super::kimi::send(text, &entry.session_id, &server, &token)
                });
                if sent {
                    self.acknowledge(session);
                }
                return Some((!sent).then_some("unreachable"));
            }
            if entry.client.as_deref() == Some(super::kimi::KAP_CLIENT) {
                return Some(Some("unreachable"));
            }
        }
        if entry.provider.reports_through_plugin() {
            let Some(listener) = inner.listeners.remove(&entry.pid) else {
                return Some(Some("unreachable"));
            };
            let sent = listener
                .reply(&hook_agents::opencode_prompt(&entry.session_id, text))
                .is_ok();
            drop(inner);
            if sent {
                self.acknowledge(session);
            }
            return Some((!sent).then_some("unreachable"));
        }
        let Some(located) = inner.hosts.get(&entry.pid).cloned() else {
            return Some(Some("unreachable"));
        };
        drop(inner);
        // Mistral Vibe's, Devin CLI's, Grok CLI's, Goose's and TRAE CLI's
        // terminal UIs read a console's keys, as Codex's does, so a paste's
        // markers would reach them as text (Goose showed `[200~…[201~` in
        // Windows Terminal, #313, and TRAE CLI, #317): their reply goes in as
        // plain keys and one Return.
        // Codex heard through a second home's hooks runs its own terminal UI (#236).
        let plain = matches!(
            entry.provider,
            models::Provider::Vibe
                | models::Provider::Devin
                | models::Provider::Codex
                | models::Provider::Grok
                | models::Provider::Goose
                | models::Provider::Traecli
        ) && (matches!(
            located.host,
            hosts::Host::WindowsTerminal { .. } | hosts::Host::Conhost
        ) || (cfg!(windows)
            && matches!(
                located.host,
                hosts::Host::Warp { .. } | hosts::Host::Orca { .. }
            )));
        #[cfg(windows)]
        let plain_typed =
            plain.then(|| hosts::deliver_codex(entry.pid as u32, &located, text, &[]).is_ok());
        #[cfg(not(windows))]
        let plain_typed: Option<bool> = plain.then_some(false);
        let one_return = hook_agents::takes_one_return(entry.provider);
        // Why nothing was typed, when the terminal says (Warp, #325).
        let mut why = "unreachable";
        let typed = plain_typed.unwrap_or_else(|| {
            let sent = hosts::deliver(entry.pid as u32, &located, text, &[]);
            if let Err(error) = &sent {
                why = error.code();
            }
            sent.is_ok()
                && (one_return || {
                    std::thread::sleep(Duration::from_millis(450));
                    hosts::deliver(entry.pid as u32, &located, "", &[]).is_ok()
                })
        });
        if typed {
            self.acknowledge(session);
        }
        Some((!typed).then_some(why))
    }

    /// Hides or shows each hook agent's sessions, as Settings say.
    /// The Claude app's two switches (#246): its Code tab's sessions, and
    /// reading Cowork's files, off until turned on.
    pub fn set_claude_desktop(&self, shown: bool, cowork: bool) {
        let mut inner = self.inner.lock().unwrap();
        if inner.claude_desktop_shown == shown && inner.cowork_read == cowork {
            return;
        }
        inner.claude_desktop_shown = shown;
        inner.cowork_read = cowork;
        if !shown || !cowork {
            inner.cowork_rows.clear();
            inner.cowork_events.clear();
            let _ = inner.cowork.scan(&[], 0.0, ContentPolicy::default(), false);
        }
        let t = now();
        self.publish(&mut inner, t);
    }

    pub fn set_hidden_agents(&self, hidden: HashSet<models::Provider>) {
        let mut inner = self.inner.lock().unwrap();
        if inner.hidden_agents == hidden {
            return;
        }
        inner.hidden_agents = hidden.clone();
        let t = now();
        self.publish(&mut inner, t);
        drop(inner);
        // A switch turned on or off puts its agent's hooks in or takes them out.
        thread::spawn(move || sync_agent_hooks(&hidden));
    }

    /// Whether the session's own tab or pane is in front in its terminal
    /// (#210). None for a session no local terminal shows, or one whose
    /// terminal can't tell: Codex found by folder, remote and background ones.
    fn terminal_shown(&self, session: &str) -> Option<bool> {
        let (pid, located) = {
            let inner = self.inner.lock().unwrap();
            let found = inner.sessions.iter().find(|s| s.id == session)?;
            if found.pid <= 1 {
                return None;
            }
            (found.pid, inner.hosts.get(&found.pid).cloned()?)
        };
        if self.remote_target(session).is_some() || self.background_of(session).is_some() {
            return None;
        }
        hosts::shown(pid as u32, &located)
    }

    /// An agent team's teammate in a pane of its own: its process and the
    /// terminal that shows it, and the folder it works in (#311).
    fn teammate_host(&self, lead: &str, name: &str) -> Option<(u32, hosts::Located, String)> {
        let (pid, cwd) = {
            let inner = self.inner.lock().unwrap();
            let link = inner
                .pane_links
                .values()
                .flatten()
                .find(|l| l.lead == lead && l.name == name)?;
            let cwd = inner
                .sessions
                .iter()
                .find(|s| s.id == lead)
                .map(|s| s.cwd.clone())
                .unwrap_or_default();
            (link.pid, cwd)
        };
        if !hosts::process::is_running(pid) {
            return None;
        }
        Some((pid, hosts::locate(pid)?, cwd))
    }

    /// Shows a teammate's own pane; one inside its lead shows the lead (#311).
    fn open_teammate(&self, lead: &str, name: &str) -> OpenResult {
        let Some((pid, located, cwd)) = self.teammate_host(lead, name) else {
            return self.open(lead);
        };
        if hosts::focus(pid, &located, &cwd) {
            self.acknowledge(lead);
            OpenResult::Opened
        } else if let Some((program, arguments)) = hosts::detached(pid, &located) {
            // Claude Code's own tmux server for teams started outside tmux.
            if background::agent_in_terminal(std::path::Path::new(&program), &arguments, None) {
                OpenResult::Opened
            } else {
                OpenResult::Detached
            }
        } else {
            OpenResult::Missing
        }
    }

    /// Types a reply into a teammate's own pane (#311). Only a teammate at
    /// rest takes one; its asks wait in the lead's terminal, never its own.
    fn reply_teammate(&self, lead: &str, name: &str, text: &str) -> Option<&'static str> {
        // Claude Code queues what is typed while it works, as for any session.
        let Some((pid, located, _)) = self.teammate_host(lead, name) else {
            return Some("unreachable");
        };
        match hosts::deliver(pid, &located, text, &[]) {
            Ok(()) => None,
            Err(error) => Some(error.code()),
        }
    }

    /// Open, telling a tmux or zellij with no terminal attached from a
    /// window not found (#235).
    fn open(&self, session: &str) -> OpenResult {
        if self.open_found(session) {
            OpenResult::Opened
        } else if self.detached_of(session).is_some() {
            OpenResult::Detached
        } else {
            OpenResult::Missing
        }
    }

    /// The session's own host, from its pid.
    fn located_of(&self, session: &str) -> Option<(u32, hosts::Located)> {
        let inner = self.inner.lock().unwrap();
        let s = inner.sessions.iter().find(|s| s.id == session)?;
        let located = inner.hosts.get(&s.pid)?.clone();
        Some((s.pid as u32, located))
    }

    /// What attaches the session's tmux or zellij, when no terminal shows it.
    fn detached_of(&self, session: &str) -> Option<(String, Vec<String>)> {
        let (pid, located) = self.located_of(session)?;
        hosts::detached(pid, &located)
    }

    /// Attaches the session's detached tmux or zellij in a new terminal
    /// window. The command line is worked out here again, never taken from
    /// the page.
    fn attach_detached(&self, session: &str) -> bool {
        let Some((program, arguments)) = self.detached_of(session) else {
            return false;
        };
        let ok = background::agent_in_terminal(std::path::Path::new(&program), &arguments, None);
        if ok {
            self.acknowledge(session);
        }
        ok
    }

    /// Lets Qwen Code's, Kiro CLI's, CodeBuddy's, Command Code's, MiniMax's
    /// and TRAE CLI's held requests go unanswered, so they ask in their own
    /// dialog: the person went to answer there (#239, #238, #319, #324, #320,
    /// #317).
    fn release_held(&self, session: &str) {
        let mut inner = self.inner.lock().unwrap();
        if inner.hook_agents.entry(session).is_none_or(|e| {
            !matches!(
                e.provider,
                models::Provider::Qwen
                    | models::Provider::Kiro
                    | models::Provider::Codebuddy
                    | models::Provider::Commandcode
                    | models::Provider::Minimax
                    | models::Provider::Traecli
            )
        }) {
            return;
        }
        let held: Vec<String> = inner
            .agent_pending
            .iter()
            .filter(|(_, p)| p.session == session)
            .map(|(r, _)| r.clone())
            .collect();
        for request in held {
            // Dropped unanswered: the hook prints nothing, and Qwen Code asks
            // in its own dialog, which the island answers with keys.
            inner.agent_pending.remove(&request);
            inner.hook_agents.move_to_dialog(session, &request);
        }
        let t = now();
        self.publish(&mut inner, t);
    }

    /// What Kiro CLI's session files add to an event (#238): at a start, a
    /// prompt or a turn's end, its model and, with previews on, its title
    /// from `session.json`; at a turn's end, with previews on, the reply its
    /// log holds, which its `Stop` doesn't carry.
    fn kiro_details(
        &self,
        inner: &mut Inner,
        event: &mut hook_agents::AgentEvent,
        previews: bool,
        t: Time,
    ) {
        if !matches!(
            event.kind,
            hook_agents::Kind::Started
                | hook_agents::Kind::Prompt(_)
                | hook_agents::Kind::Stopped { .. }
        ) {
            return;
        }
        let Some(folder) = hooks::installer::home_dir().and_then(|home| {
            super::kiro::session_folder(&event.session_id, &super::kiro::folder(&home))
        }) else {
            return;
        };
        let (title, model) = super::kiro::details(&folder);
        let entry = inner.hook_agents.entry(&event.id()).cloned();
        if let Some(model) = model
            && entry
                .as_ref()
                .is_none_or(|e| e.model() != Some(model.as_str()))
        {
            let mut named = event.clone();
            named.kind = hook_agents::Kind::Model(model);
            inner.hook_agents.ingest(named, t);
        }
        if previews
            && let Some(title) = title
            && entry
                .as_ref()
                .is_none_or(|e| e.title() != Some(title.as_str()))
        {
            let mut named = event.clone();
            named.kind = hook_agents::Kind::Title(title);
            inner.hook_agents.ingest(named, t);
        }
        if previews
            && let hook_agents::Kind::Stopped {
                last_text: None,
                failed,
            } = event.kind
            && let Some(reply) = super::kiro::last_turn(&folder.join("messages.jsonl"), true).reply
        {
            event.kind = hook_agents::Kind::Stopped {
                last_text: Some(reply),
                failed,
            };
        }
    }

    /// Kiro CLI's turns the person cancelled with Escape while it worked:
    /// Kiro runs no hook for that, its session's log tells (#238).
    fn end_cancelled_kiro_turns(&self, inner: &mut Inner, t: Time) {
        let Some(kiro) = hooks::installer::home_dir().map(|home| super::kiro::folder(&home)) else {
            return;
        };
        let previews = inner.engine.policy().previews;
        let open: Vec<hook_agents::Entry> = inner
            .hook_agents
            .entries()
            .filter(|e| {
                e.provider == models::Provider::Kiro
                    && e.permission.is_none()
                    && e.turn_open_since().is_some()
                    && t - e.heard > KIRO_QUIET
            })
            .cloned()
            .collect();
        for entry in open {
            let Some(started) = entry.turn_open_since() else {
                continue;
            };
            let Some(folder) = super::kiro::session_folder(&entry.session_id, &kiro) else {
                continue;
            };
            let last = super::kiro::last_turn(&folder.join("messages.jsonl"), previews);
            // Times here are seconds; the log's are milliseconds.
            if !last.ended
                || last
                    .at
                    .is_none_or(|at| (at as f64) / 1000.0 < started - 2.0)
            {
                continue;
            }
            inner.hook_agents.ingest(
                hook_agents::AgentEvent {
                    provider: models::Provider::Kiro,
                    session_id: entry.session_id.clone(),
                    pid: entry.pid,
                    cwd: Some(entry.cwd.clone()),
                    date: t,
                    kind: hook_agents::Kind::Stopped {
                        last_text: last.reply,
                        failed: false,
                    },
                },
                t,
            );
        }
    }

    /// CodeBuddy Code's turns the person ended by saying no in its own
    /// dialog, or by cancelling its question or plan there: CodeBuddy runs no
    /// hook for that, its transcript tells (#319).
    /// MiniMax's questions and plan reviews the person closed in its own
    /// dialog: a dismissed question or a skipped plan runs no hook, its store
    /// says the request no longer waits (#320).
    fn end_closed_minimax_waits(&self, inner: &mut Inner, t: Time) {
        let waits: Vec<(String, (String, PathBuf))> = inner
            .minimax_waits
            .iter()
            .map(|(id, wait)| (id.clone(), wait.clone()))
            .collect();
        for (id, (request, folder)) in waits {
            let Some(entry) = inner.hook_agents.entry(&id).cloned() else {
                inner.minimax_waits.remove(&id);
                continue;
            };
            if entry
                .permission
                .as_ref()
                .is_none_or(|p| p.request_id != request)
            {
                inner.minimax_waits.remove(&id);
                continue;
            }
            if !super::minimax::closed(&request, &folder) {
                continue;
            }
            inner.minimax_waits.remove(&id);
            inner.hook_agents.ingest(
                hook_agents::AgentEvent {
                    provider: models::Provider::Minimax,
                    session_id: entry.session_id.clone(),
                    pid: entry.pid,
                    cwd: Some(entry.cwd.clone()),
                    date: t,
                    kind: hook_agents::Kind::Stopped {
                        last_text: None,
                        failed: false,
                    },
                },
                t,
            );
        }
    }

    fn end_declined_codebuddy_turns(&self, inner: &mut Inner, t: Time) {
        let waiting: Vec<hook_agents::Entry> = inner
            .hook_agents
            .entries()
            .filter(|e| {
                e.provider == models::Provider::Codebuddy
                    && e.turn_open_since().is_some()
                    && t - e.heard > KIRO_QUIET
                    && (e.is_asking()
                        || e.in_dialog
                        || e.permission
                            .as_ref()
                            .is_some_and(super::codebuddy::answered_by_keys))
            })
            .cloned()
            .collect();
        for entry in waiting {
            let id = hook_agents::id(models::Provider::Codebuddy, &entry.session_id);
            let Some(path) = inner.codebuddy_transcripts.get(&id) else {
                continue;
            };
            if !super::codebuddy::declined(Path::new(path)) {
                continue;
            }
            inner.hook_agents.ingest(
                hook_agents::AgentEvent {
                    provider: models::Provider::Codebuddy,
                    session_id: entry.session_id.clone(),
                    pid: entry.pid,
                    cwd: Some(entry.cwd.clone()),
                    date: t,
                    kind: hook_agents::Kind::Stopped {
                        last_text: None,
                        failed: false,
                    },
                },
                t,
            );
        }
        let alive: std::collections::HashSet<String> = inner
            .hook_agents
            .entries()
            .map(|e| hook_agents::id(e.provider, &e.session_id))
            .collect();
        inner
            .codebuddy_transcripts
            .retain(|id, _| alive.contains(id));
    }

    /// A Kimi Code session its own server holds (#240).
    fn kimi_served(&self, session: &str) -> Option<hook_agents::Entry> {
        let inner = self.inner.lock().unwrap();
        inner
            .hook_agents
            .entry(session)
            .filter(|e| {
                e.provider == models::Provider::Kimi
                    && e.client.as_deref() == Some(super::kimi::KAP_CLIENT)
            })
            .cloned()
    }

    fn open_found(&self, session: &str) -> bool {
        self.release_held(session);
        let desktop = {
            let inner = self.inner.lock().unwrap();
            inner
                .sessions
                .iter()
                .find(|s| s.id == session && s.origin.is_some())
                .cloned()
        };
        if let Some(found) = desktop {
            // The Claude app shows it; no terminal does (#246).
            let link = super::claude_desktop::app_session_id(
                &found,
                &super::claude_desktop::data_folders_here(),
            )
            .and_then(|id| super::claude_desktop::link(&id));
            let ok = super::claude_desktop::open(link.as_deref());
            if ok {
                self.acknowledge(session);
            }
            return ok;
        }
        // `dsh web` shows its sessions on its own page in the browser; the
        // Desktop app and a terminal come forward as any app's (#321).
        let deepseek_page = {
            let inner = self.inner.lock().unwrap();
            inner
                .hook_agents
                .entry(session)
                .filter(|e| e.provider == models::Provider::Deepseek)
                .and_then(|e| super::deepseek::page(e.client.as_deref()))
        };
        if let Some(page) = deepseek_page
            && crate::programs::open_link(&page)
        {
            self.acknowledge(session);
            return true;
        }
        if let Some(entry) = self.kimi_served(session) {
            // `kimi web` shows it in the browser, at its own page; the Kimi
            // Code app in its window, by its own process (#240).
            let kimi = hooks::installer::home_dir().map(|home| super::kimi::folder(&home));
            if let Some(kimi) = kimi
                && let Some(server) =
                    super::kimi::server(entry.pid.max(0) as u32, entry.client.as_deref(), &kimi)
            {
                let ok = if server.product == super::kimi::APP_PRODUCT {
                    super::kimi::raise_app(server.pid)
                } else {
                    let page = super::kimi::page(
                        &server,
                        &entry.session_id,
                        super::kimi::token(&kimi).as_deref(),
                    );
                    crate::programs::open_link(&page)
                };
                if ok {
                    self.acknowledge(session);
                    return true;
                }
            }
        }
        if let Some((link, pid)) = self.remote_target(session)
            && let Some(wsl) = &link.wsl
        {
            let ok = self.open_in_wsl(&link, wsl, pid, session);
            if ok {
                self.acknowledge(session);
            }
            return ok;
        }
        if let Some((link, pid)) = self.remote_target(session) {
            // Its pane comes forward in the host's tmux; no window here shows it.
            let mut ok = link.focus(pid, session);
            // A container's session: its devcontainer's VS Code window, else
            // a terminal attached to its tmux (issue #330).
            if link.is_container()
                && let Some((engine, found)) = link.container()
            {
                let pane = {
                    let inner = self.inner.lock().unwrap();
                    inner
                        .remote
                        .snapshots
                        .get(&link.alias)
                        .and_then(|s| remote::Link::pane_of(s, session))
                };
                ok = if let Some(folder) =
                    found.folder.as_deref().filter(|_| containers::has_editor())
                {
                    crate::programs::open_link(&containers::editor_url(
                        folder,
                        found.workspace.as_deref(),
                    ))
                } else if let Some((socket, pane)) = pane.filter(|_| ok) {
                    background::agent_in_terminal(
                        &engine.binary,
                        &containers::attach_args(&found, &socket, &pane),
                        None,
                    )
                } else {
                    ok
                };
            }
            if ok {
                self.acknowledge(session);
            }
            return ok;
        }
        if let Some(details) = self.background_of(session) {
            // Attaching also brings back a session that has stopped.
            let arguments = ["attach".to_owned(), details.job];
            let ok = background::in_terminal(&arguments, details.config_home.as_deref(), None);
            if ok {
                self.acknowledge(session);
            }
            return ok;
        }
        // A Codex chat of Orca's is known by its own process, and has no
        // terminal among those looked through below (#630).
        #[cfg(any(windows, target_os = "linux"))]
        {
            let chat = {
                let inner = self.inner.lock().unwrap();
                inner
                    .local_codex
                    .iter()
                    .find(|s| s.id == session && s.chat)
                    .map(|s| (s.pid, s.cwd.clone()))
            };
            if let Some((pid, cwd)) = chat {
                let ok = hosts::locate(pid).is_some_and(|l| hosts::focus(pid, &l, &cwd));
                if ok {
                    self.acknowledge(session);
                }
                return ok;
            }
        }
        let codex_target = {
            let inner = self.inner.lock().unwrap();
            inner
                .sessions
                .iter()
                .find(|s| s.id == session && s.codex_server())
                .map(|s| {
                    (
                        s.name.clone(),
                        s.cwd.clone(),
                        inner
                            .sessions
                            .iter()
                            .filter(|other| other.id != session && other.codex_server())
                            .map(|other| other.cwd.clone())
                            .collect::<Vec<_>>(),
                    )
                })
        };
        if let Some((name, cwd, others)) = codex_target {
            // Codex's terminal titles carry the thread's own name; with
            // previews off the list shows the folder's instead, which can't
            // tell two terminals in one folder apart.
            let name = self
                .codex()
                .and_then(|c| c.thread_name(session))
                .unwrap_or(name);
            let ok = hosts::focus_codex(session, &cwd, &name, &others);
            if ok {
                self.acknowledge(session);
            }
            return ok;
        }
        let target = {
            let inner = self.inner.lock().unwrap();
            inner
                .sessions
                .iter()
                .find(|s| s.id == session)
                .and_then(|s| {
                    inner
                        .hosts
                        .get(&s.pid)
                        .cloned()
                        .map(|l| (s.pid, l, s.cwd.clone()))
                })
        };
        let Some((pid, located, cwd)) = target else {
            return false;
        };
        let ok = hosts::focus(pid as u32, &located, &cwd);
        if ok {
            self.acknowledge(session);
        }
        ok
    }
}

fn host_kind(host: &hosts::Host) -> HostKind {
    match host {
        hosts::Host::WindowsTerminal { .. } => HostKind::WindowsTerminal,
        hosts::Host::Vscode { .. } => HostKind::Vscode,
        hosts::Host::JetBrains { .. } => HostKind::Jetbrains,
        hosts::Host::Conhost => HostKind::Conhost,
        hosts::Host::Wezterm { .. } => HostKind::Wezterm,
        hosts::Host::Tmux { .. } => HostKind::Tmux,
        hosts::Host::Zellij { .. } => HostKind::Zellij,
        hosts::Host::Herdr { .. } => HostKind::Herdr,
        hosts::Host::Kitty { .. } => HostKind::Kitty,
        hosts::Host::Alacritty { .. } => HostKind::Alacritty,
        hosts::Host::Warp { .. } => HostKind::Warp,
        // To the person both are a tab of the terminal they know.
        hosts::Host::LinuxTab { .. } | hosts::Host::OwnWindow { .. } => HostKind::LinuxTab,
        hosts::Host::Orca { .. } => HostKind::Orca,
        hosts::Host::OrcaChat { .. } => HostKind::OrcaChat,
        hosts::Host::App { .. } => HostKind::App,
        hosts::Host::Unknown => HostKind::Unknown,
    }
}

/// The Claude Code config folder whose account the limits are read for;
/// None until a session has run, which means `%USERPROFILE%\.claude`.
static ACCOUNT_FOLDER: Mutex<Option<PathBuf>> = Mutex::new(None);

pub fn account_folder() -> Option<PathBuf> {
    ACCOUNT_FOLDER.lock().ok().and_then(|folder| folder.clone())
}

/// Each config folder's running sessions.
fn records_by_home(by_home: &[(PathBuf, Vec<RegistryFile>)]) -> Vec<(PathBuf, Vec<SessionRecord>)> {
    by_home
        .iter()
        .map(|(claude, files)| {
            (
                claude.clone(),
                registry::scan(files, pid_domains(), process_start).records,
            )
        })
        .collect()
}

/// Stays with the account in use while it runs a session, else follows the
/// session that changed last; with none running, the one before stays.
fn note_account_folder(records: &[(PathBuf, Vec<SessionRecord>)], home: Option<&Path>) {
    let Ok(mut current) = ACCOUNT_FOLDER.lock() else {
        return;
    };
    // Before any is chosen the limits read ~/.claude's account.
    let previous = current.clone().or_else(|| home.map(|h| h.join(".claude")));
    if let Some(folder) = registry::account_home(records, previous.as_deref()) {
        *current = Some(folder);
    }
}

/// Every registry folder's files, with their contents, by config folder.
fn registry_files_by_home(home: &Path) -> Vec<(PathBuf, Vec<RegistryFile>)> {
    registry::homes(home)
        .into_iter()
        .map(|claude| {
            let files = folder_files(&claude.join("sessions"));
            (claude, files)
        })
        .collect()
}

/// Every file of every registry folder, with its contents.
fn registry_files(home: &Path) -> Vec<RegistryFile> {
    registry_files_by_home(home)
        .into_iter()
        .flat_map(|(_, files)| files)
        .collect()
}

/// The record files of one registry folder.
fn folder_files(folder: &Path) -> Vec<RegistryFile> {
    let Ok(entries) = std::fs::read_dir(folder) else {
        return Vec::new();
    };
    let mut files = Vec::new();
    for entry in entries.filter_map(Result::ok) {
        let name = entry.file_name().to_string_lossy().into_owned();
        if registry::pid_of_file(&name).is_none() {
            continue;
        }
        let data = entry
            .metadata()
            .ok()
            .filter(|m| m.len() < registry::MAX_RECORD_BYTES as u64)
            .and_then(|_| std::fs::read(entry.path()).ok());
        files.push(RegistryFile { name, data });
    }
    files
}

/// When the process with `pid` started, or None when none runs.
fn process_start(pid: i32) -> Option<Time> {
    if pid <= 0 {
        return None;
    }
    #[cfg(any(windows, target_os = "linux"))]
    {
        hosts::process::started_at(pid as u32)
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        // `ps -o lstart` in UTC is the format Claude Code records.
        let out = std::process::Command::new("ps")
            .env("TZ", "UTC")
            .args(["-o", "lstart=", "-p", &pid.to_string()])
            .output()
            .ok()?;
        registry::proc_start(String::from_utf8_lossy(&out.stdout).trim())
    }
}

/// `<home>/projects/*/<id>.jsonl` in either Claude Code home.
fn find_transcript(home: &Path, id: &str) -> Option<PathBuf> {
    let name = format!("{id}.jsonl");
    for claude in registry::homes(home) {
        let Ok(projects) = std::fs::read_dir(claude.join("projects")) else {
            continue;
        };
        for project in projects.filter_map(Result::ok) {
            let candidate = project.path().join(&name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }
    None
}

fn rand_id() -> u128 {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).unwrap_or_default();
    u128::from_le_bytes(bytes)
}

// MARK: Commands

// MARK: Remote hosts

impl Service {
    /// Starts a connection for each host listed while the switch is on, and
    /// ends the others (sessions::remote, docs/remote-hosts.md).
    pub fn set_remote_hosts(self: &Arc<Self>, wanted: Vec<String>) {
        let mut inner = self.inner.lock().unwrap();
        let gone: Vec<String> = inner
            .remote
            .links
            .keys()
            .filter(|a| {
                !containers::is_container(a) && !super::wsl::is_wsl(a) && !wanted.contains(a)
            })
            .cloned()
            .collect();
        for alias in gone {
            self.drop_link(&mut inner, &alias);
        }
        if wanted.is_empty() {
            return;
        }
        let Some(target) = self.remote_target_address(&mut inner) else {
            return;
        };
        for alias in wanted {
            if inner.remote.links.contains_key(&alias) {
                continue;
            }
            let snapshots = Arc::downgrade(self);
            let states = Arc::downgrade(self);
            let link = remote::Link::start(
                &alias,
                hooks::APP_ID,
                target.clone(),
                move |alias, snapshot| {
                    if let Some(service) = snapshots.upgrade() {
                        service.ingest_remote(alias, snapshot);
                    }
                },
                move |alias, state| {
                    // A host that went away takes its sessions with it, and
                    // nothing else waits on it.
                    if let Some(service) = states.upgrade() {
                        if !matches!(state, remote::State::Connected { .. }) {
                            let mut inner = service.inner.lock().unwrap();
                            if inner.remote.snapshots.remove(alias).is_some() {
                                drop(inner);
                                service.tick();
                            }
                        }
                        let _ = service.app.emit("sessions-remote-hosts", ());
                    }
                },
            );
            // The host's Codex, joined through a pipe to its socket while
            // the link says its daemon runs (issue #200).
            let ready = Arc::downgrade(&link);
            let host = alias.clone();
            let connector: super::codex::client::Connector = Box::new(move || {
                let link = ready.upgrade()?;
                if !link.codex_ready() {
                    return None;
                }
                Some(
                    remote::CodexPipe::open(&host)
                        .map(|pipe| Box::new(pipe) as Box<dyn super::codex::client::Duplex>),
                )
            });
            let wake = self.wake.lock().unwrap().clone();
            let codex = CodexClient::start_remote(&alias, connector, move || {
                if let Some(wake) = &wake {
                    let _ = wake.send(());
                }
            });
            self.remote_codex
                .lock()
                .unwrap()
                .insert(alias.clone(), codex);
            inner.remote.links.insert(alias, link);
        }
    }

    /// Ends a host's or a container's link and forgets what it showed.
    fn drop_link(&self, inner: &mut Inner, alias: &str) {
        if let Some(link) = inner.remote.links.remove(alias) {
            link.stop();
        }
        if let Some(codex) = self.remote_codex.lock().unwrap().remove(alias) {
            codex.stop();
        }
        inner.remote.snapshots.remove(alias);
        inner.remote.failures.remove(alias);
        inner.remote.tails.retain(|(a, _), _| a != alias);
    }

    /// Starts a link for each container picked while the switch is on, and
    /// ends the others (sessions::containers, docs/containers.md).
    pub fn set_containers(self: &Arc<Self>, wanted: Vec<containers::Target>) {
        let mut inner = self.inner.lock().unwrap();
        let aliases: Vec<String> = wanted.iter().map(containers::Target::alias).collect();
        let gone: Vec<String> = inner
            .remote
            .links
            .keys()
            .filter(|a| containers::is_container(a) && !aliases.contains(a))
            .cloned()
            .collect();
        for alias in gone {
            self.drop_link(&mut inner, &alias);
        }
        for target in wanted {
            let alias = target.alias();
            if inner.remote.links.contains_key(&alias) {
                continue;
            }
            crate::diagnostics::log::info("remote", &format!("container {} added", target.title()));
            let link = remote::Link::start_container(
                target,
                hooks::APP_ID,
                self.hook_sink(),
                self.on_look(),
                self.on_link_state("container"),
            );
            // Codex in the container, through `docker exec` to its daemon's socket.
            let ready = Arc::downgrade(&link);
            let connector: super::codex::client::Connector = Box::new(move || {
                let link = ready.upgrade()?;
                if !link.codex_ready() {
                    return None;
                }
                let (engine, found) = link.container()?;
                Some(
                    remote::CodexPipe::open_container(&engine, &found)
                        .map(|pipe| Box::new(pipe) as Box<dyn super::codex::client::Duplex>),
                )
            });
            let wake = self.wake.lock().unwrap().clone();
            let codex = CodexClient::start_remote(&alias, connector, move || {
                if let Some(wake) = &wake {
                    let _ = wake.send(());
                }
            });
            self.remote_codex
                .lock()
                .unwrap()
                .insert(alias.clone(), codex);
            inner.remote.links.insert(alias, link);
        }
    }

    /// Starts a link for each WSL distribution added while the switch is on,
    /// and ends the others (sessions::wsl, docs/wsl.md).
    pub fn set_wsl(self: &Arc<Self>, wanted: Vec<super::wsl::Target>) {
        let mut inner = self.inner.lock().unwrap();
        let aliases: Vec<String> = wanted.iter().map(super::wsl::Target::alias).collect();
        let gone: Vec<String> = inner
            .remote
            .links
            .keys()
            .filter(|a| super::wsl::is_wsl(a) && !aliases.contains(a))
            .cloned()
            .collect();
        for alias in gone {
            self.drop_link(&mut inner, &alias);
        }
        for target in wanted {
            let alias = target.alias();
            if inner.remote.links.contains_key(&alias) {
                continue;
            }
            crate::diagnostics::log::info("remote", &format!("WSL {} added", target.title()));
            let link = remote::Link::start_wsl(
                target,
                super::wsl::Tool::system(),
                hooks::APP_ID,
                self.hook_sink(),
                self.on_look(),
                self.on_link_state("WSL"),
            );
            // Codex there, through `wsl.exe` to its daemon's socket.
            let ready = Arc::downgrade(&link);
            let connector: super::codex::client::Connector = Box::new(move || {
                let link = ready.upgrade()?;
                let wsl = link.wsl.as_ref()?;
                // Taken first: a link that ends from here on ends the pipe too.
                let over = wsl.over.lock().unwrap().clone();
                if !link.codex_ready() {
                    return None;
                }
                Some(
                    remote::CodexPipe::open_wsl(wsl, over)
                        .map(|pipe| Box::new(pipe) as Box<dyn super::codex::client::Duplex>),
                )
            });
            let wake = self.wake.lock().unwrap().clone();
            let codex = CodexClient::start_remote(&alias, connector, move || {
                if let Some(wake) = &wake {
                    let _ = wake.send(());
                }
            });
            self.remote_codex
                .lock()
                .unwrap()
                .insert(alias.clone(), codex);
            inner.remote.links.insert(alias, link);
        }
    }

    /// Where a relay's hooks go: the same handler as this computer's.
    fn hook_sink(self: &Arc<Self>) -> remote::HookSink {
        let service = Arc::downgrade(self);
        Arc::new(move |connection| {
            if let Some(service) = service.upgrade() {
                service.on_hook(connection);
            }
        })
    }

    fn on_look(self: &Arc<Self>) -> impl Fn(&str, remote::Snapshot) + Send + 'static {
        let service = Arc::downgrade(self);
        move |alias, snapshot| {
            if let Some(service) = service.upgrade() {
                service.ingest_remote(alias, snapshot);
            }
        }
    }

    /// A container or a distribution that went away takes its sessions with
    /// it; `kind` names it in the log.
    fn on_link_state(
        self: &Arc<Self>,
        kind: &'static str,
    ) -> impl Fn(&str, &remote::State) + Send + 'static {
        let service = Arc::downgrade(self);
        move |alias, state| {
            crate::diagnostics::log::info(
                "remote",
                &format!("{kind} {} {}", remote::host_title(alias), state_kind(state)),
            );
            if let Some(service) = service.upgrade() {
                if !matches!(state, remote::State::Connected { .. }) {
                    let mut inner = service.inner.lock().unwrap();
                    if inner.remote.snapshots.remove(alias).is_some() {
                        drop(inner);
                        service.tick();
                    }
                }
                let _ = service.app.emit("sessions-remote-hosts", ());
            }
        }
    }

    /// Where the hosts' sockets are forwarded to: on Windows a loopback port
    /// that takes only these links' connections; elsewhere the island's socket.
    fn remote_target_address(self: &Arc<Self>, inner: &mut Inner) -> Option<String> {
        #[cfg(windows)]
        {
            if inner.remote.bridge.is_none() {
                let allowed = Arc::downgrade(self);
                let handler = Arc::downgrade(self);
                let port = remote::bridge::serve(
                    move |pid| {
                        allowed.upgrade().is_some_and(|service| {
                            let inner = service.inner.lock().unwrap();
                            inner.remote.is_peer(Some(pid))
                        })
                    },
                    move |connection| {
                        if let Some(service) = handler.upgrade() {
                            service.on_hook(connection);
                        }
                    },
                )
                .ok()?;
                inner.remote.bridge = Some(port);
            }
            inner.remote.bridge.map(|port| format!("127.0.0.1:{port}"))
        }
        #[cfg(not(windows))]
        {
            let _ = inner;
            Some(hooks::transport::endpoint(hooks::APP_ID))
        }
    }

    /// One look at a host: its sessions for the next tick, and the new lines
    /// of their transcripts now.
    fn ingest_remote(&self, alias: &str, snapshot: remote::Snapshot) {
        let mut inner = self.inner.lock().unwrap();
        if !inner.remote.links.contains_key(alias) {
            return;
        }
        let t = now();
        let changed = inner
            .remote
            .snapshots
            .get(alias)
            .map(|s| s.records.iter().map(|r| &r.session_id).collect::<Vec<_>>())
            != Some(snapshot.records.iter().map(|r| &r.session_id).collect());
        let owners: HashMap<&String, &String> = snapshot
            .transcripts
            .iter()
            .map(|(id, path)| (path, id))
            .collect();
        let policy = inner.engine.policy();
        let mut facts_by_session: Vec<(String, Vec<models::TranscriptFact>)> = Vec::new();
        for chunk in &snapshot.chunks {
            let Some(session) = owners.get(&chunk.path) else {
                continue;
            };
            let key = (alias.to_string(), chunk.path.clone());
            let entry = inner.remote.tails.entry(key).or_insert_with(|| {
                (
                    remote::Tail::default(),
                    TranscriptReader::new(policy, &chunk.path),
                )
            });
            let (lines, restarted) = entry.0.take(chunk);
            if restarted && chunk.offset == 0 {
                entry.1 = TranscriptReader::new(policy, &chunk.path);
            }
            let mut facts = Vec::new();
            for line in lines {
                let line = remote::shift_line(&line, snapshot.clock_offset);
                facts.extend(entry.1.parse(&line, t, &NoPricing));
            }
            if !facts.is_empty() {
                facts_by_session.push(((*session).clone(), facts));
            }
        }
        let live: HashSet<String> = snapshot.transcripts.values().cloned().collect();
        inner
            .remote
            .tails
            .retain(|(a, path), _| a != alias || live.contains(path));
        for (session, facts) in facts_by_session {
            inner.engine.ingest_facts(&session, &facts, t);
        }
        inner.remote.snapshots.insert(alias.to_string(), snapshot);
        drop(inner);
        // A session that came or went shows at once, not at the next tick.
        if changed {
            self.tick();
        }
    }

    /// The connection and the host's process number of a remote session.
    fn remote_target(&self, session: &str) -> Option<(Arc<remote::Link>, i32)> {
        let inner = self.inner.lock().unwrap();
        let current = inner.sessions.iter().find(|s| s.id == session)?;
        let alias = current.remote.as_ref()?;
        Some((inner.remote.links.get(alias)?.clone(), current.pid))
    }

    /// None when the session is not on a remote host.
    fn reply_remote(
        &self,
        session: &str,
        text: &str,
        images: &[String],
    ) -> Option<Option<&'static str>> {
        let (link, pid) = {
            let inner = self.inner.lock().unwrap();
            let current = inner.sessions.iter().find(|s| s.id == session)?;
            let alias = current.remote.clone()?;
            if !models::can_reply(current) {
                return Some(Some(
                    if current.phase.is_waiting() || current.waiting_for.is_some() {
                        "waiting"
                    } else {
                        "unreachable"
                    },
                ));
            }
            if inner.engine.permission(session).is_some()
                || inner.pending.values().any(|p| p.session == session)
            {
                return Some(Some("waiting"));
            }
            match inner.remote.links.get(&alias) {
                Some(link) => (link.clone(), current.pid),
                None => return Some(Some("unreachable")),
            }
        };
        if text.trim().is_empty() && images.is_empty() {
            return Some(Some("unreachable"));
        }
        let refusal = match &link.wsl {
            Some(wsl) if self.pane_in(&link.alias, session).is_none() => {
                self.reply_in_wsl(&link, wsl, pid, session, text, images)
            }
            _ => link.type_reply(pid, session, text, images),
        };
        if refusal.is_none() {
            self.acknowledge(session);
        }
        Some(refusal)
    }

    /// The tmux socket and pane a host's session runs in, at the last look.
    fn pane_in(&self, alias: &str, session: &str) -> Option<(String, String)> {
        let inner = self.inner.lock().unwrap();
        let snapshot = inner.remote.snapshots.get(alias)?;
        remote::Link::pane_of(snapshot, session)
    }

    /// The pictures of a reply as the session's WSL distribution sees them
    /// (#657). None when it isn't in one; an error when they're out of its reach.
    fn pictures_in_wsl(
        &self,
        session: &str,
        images: &[String],
    ) -> Option<Result<Vec<String>, &'static str>> {
        if images.is_empty() {
            return None;
        }
        let (link, _) = self.remote_target(session)?;
        let wsl = link.wsl.as_ref()?;
        let info = link.info.lock().unwrap();
        let mounts = info.as_ref().map(|i| i.mounts.as_slice()).unwrap_or(&[]);
        Some(
            images
                .iter()
                .map(|path| super::wsl::linux_path(path, mounts, &wsl.target.name))
                .collect::<Option<Vec<String>>>()
                .ok_or("unreachable"),
        )
    }

    /// The `wsl.exe` whose console shows a session's terminal (#657). A mark
    /// put in the terminal's title for a moment tells it from the others.
    fn console_in_wsl(
        &self,
        link: &remote::Link,
        wsl: &remote::Wsl,
        terminal: &remote::Terminal,
    ) -> Result<u32, Option<remote::Unnamed>> {
        // One at a time: a second mark would take the first for the title to
        // give back.
        static ONE: Mutex<()> = Mutex::new(());
        // Its terminal stays the same while it runs, but tmux can show a
        // pane elsewhere, and a Codex thread can be resumed elsewhere.
        let lasting = match terminal {
            remote::Terminal::Claude { pid, session } => {
                let inner = self.inner.lock().unwrap();
                let snapshot = inner.remote.snapshots.get(&link.alias);
                snapshot
                    .filter(|s| !s.panes.contains_key(*session))
                    .and_then(|s| s.places.get(*session)?.tty.clone())
                    .map(|tty| (*pid, tty))
            }
            remote::Terminal::Codex { .. } => None,
        };
        let born = |pid: u32| hosts::process::started_at(pid).map(f64::to_bits);
        let known = lasting
            .as_ref()
            .and_then(|key| wsl.consoles.lock().unwrap().get(key).copied());
        if let Some((pid, at)) = known
            && born(pid) == Some(at)
        {
            return Ok(pid);
        }
        let _one = ONE.lock().unwrap_or_else(|e| e.into_inner());
        let candidates = super::wsl::clients(&wsl.target.name);
        let before = hosts::console_titles(&candidates);
        let mark = hosts::warp::mark();
        let found = super::wsl::marked(
            &candidates,
            &mark,
            &|| link.name_terminal(terminal, &mark),
            &hosts::console_titles,
            Duration::from_millis(2500),
        );
        match found {
            Ok(pid) => {
                let title = candidates
                    .iter()
                    .position(|c| *c == pid)
                    .and_then(|at| before[at].clone())
                    .map(|(_, title)| title);
                hosts::restore_title(pid, title.unwrap_or_default(), mark);
                if let (Some(key), Some(at)) = (lasting, born(pid)) {
                    wsl.consoles.lock().unwrap().insert(key, (pid, at));
                }
            }
            // Something else shows it (screen, an SSH session): the mark goes.
            Err(None) => {
                let _ = link.name_terminal(terminal, "");
            }
            Err(Some(_)) => {}
        }
        found
    }

    /// Types a reply into the Windows tab a session in WSL is in (#657).
    fn reply_in_wsl(
        &self,
        link: &remote::Link,
        wsl: &remote::Wsl,
        pid: i32,
        session: &str,
        text: &str,
        images: &[String],
    ) -> Option<&'static str> {
        // The registry is read again right before, as on this computer.
        if let Some(refusal) = link.refusal(pid, session) {
            return Some(refusal);
        }
        let console =
            match self.console_in_wsl(link, wsl, &remote::Terminal::Claude { pid, session }) {
                Ok(console) => console,
                Err(Some(remote::Unnamed::Refused(why))) => return Some(why),
                Err(_) => return Some("wslTabNotFound"),
            };
        let Some(located) = hosts::locate(console) else {
            return Some("unreachable");
        };
        let before_return = || {
            let asking = {
                let inner = self.inner.lock().unwrap();
                inner.engine.permission(session).is_some()
                    || inner.pending.values().any(|p| p.session == session)
            };
            match link.refusal(pid, session) {
                Some("waiting") => Err(hosts::DeliveryError::Asked),
                Some(_) => Err(hosts::DeliveryError::Unreachable),
                None if asking => Err(hosts::DeliveryError::Asked),
                None => Ok(()),
            }
        };
        hosts::deliver_checked(console, &located, text, images, &before_return)
            .err()
            .map(|error| error.code())
    }

    /// Brings forward what shows a session in WSL (#657): the editor window
    /// its terminal is in, its tab, or a new one on a tmux nobody shows.
    fn open_in_wsl(&self, link: &remote::Link, wsl: &remote::Wsl, pid: i32, session: &str) -> bool {
        let (cwd, editor) = {
            let inner = self.inner.lock().unwrap();
            let Some(current) = inner.sessions.iter().find(|s| s.id == session) else {
                return false;
            };
            let place = inner
                .remote
                .snapshots
                .get(&link.alias)
                .and_then(|s| s.places.get(session));
            (current.cwd.clone(), place.and_then(|p| p.editor.clone()))
        };
        let open_editor = |editor: &str| {
            containers::opens(editor)
                && super::wsl::editor_url(editor, &wsl.target.name, &cwd)
                    .is_some_and(|url| crate::programs::open_link(&url))
        };
        if let Some(editor) = editor {
            return open_editor(&editor);
        }
        let terminal = if self.codex_owner(session).is_some() {
            remote::Terminal::Codex {
                thread: session,
                cwd: &cwd,
            }
        } else {
            remote::Terminal::Claude { pid, session }
        };
        if self.pane_in(&link.alias, session).is_some() {
            link.focus(pid, session);
        }
        match self.console_in_wsl(link, wsl, &terminal) {
            Ok(console) => {
                hosts::locate(console).is_some_and(|located| hosts::focus(console, &located, &cwd))
            }
            Err(Some(remote::Unnamed::Detached(socket, pane))) => background::agent_in_terminal(
                &super::wsl::Tool::system().program,
                &super::wsl::attach_args(&wsl.target, &socket, &pane),
                None,
            ),
            Err(Some(remote::Unnamed::Editor(editor))) => open_editor(&editor),
            Err(_) => false,
        }
    }

    fn remote_statuses(&self, hosts: &[String]) -> Vec<RemoteHostStatus> {
        let inner = self.inner.lock().unwrap();
        hosts
            .iter()
            .map(|alias| {
                let link = inner.remote.links.get(alias);
                RemoteHostStatus {
                    alias: alias.clone(),
                    state: link.map(|l| l.state.lock().unwrap().clone()),
                    busy: inner.remote.busy.contains(alias),
                    failure: inner.remote.failures.get(alias).cloned(),
                    users: link
                        .and_then(|l| l.wsl.as_ref())
                        .map(|w| w.users.lock().unwrap().clone())
                        .unwrap_or_default(),
                }
            })
            .collect()
    }

    fn change_remote_hooks(&self, alias: &str, install: bool) -> Result<(), String> {
        let link = {
            let mut inner = self.inner.lock().unwrap();
            let link = inner
                .remote
                .links
                .get(alias)
                .cloned()
                .ok_or("The host isn’t connected")?;
            if !inner.remote.busy.insert(alias.to_string()) {
                return Err("Already working on it".into());
            }
            inner.remote.failures.remove(alias);
            link
        };
        let _ = self.app.emit("sessions-remote-hosts", ());
        let run = |mode: &str, input: &[String]| link.one_shot(mode, input);
        let result = if install {
            link.look_up()
                .and_then(|info| remote::install_with(&run, &info, hooks::APP_ID))
        } else {
            let marker = link.marker();
            remote::remove_with(&run, &marker, hooks::APP_ID)
        };
        if result.is_ok() {
            link.mark_hooks(install);
            // The hooks write to the socket the connection forwards; a fresh
            // one is sure to have it. A container's relay runs on.
            if install && !link.has_relay() {
                link.reconnect();
            }
            // A distribution let go of is looked at again, as one just set up.
            let connected = matches!(*link.state.lock().unwrap(), remote::State::Connected { .. });
            if install && link.wsl.is_some() && !connected {
                link.reconnect();
            }
        }
        {
            let mut inner = self.inner.lock().unwrap();
            inner.remote.busy.remove(alias);
            if let Err(reason) = &result {
                inner
                    .remote
                    .failures
                    .insert(alias.to_string(), reason.clone());
            }
        }
        let _ = self.app.emit("sessions-remote-hosts", ());
        result
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RemoteHostStatus {
    alias: String,
    /// None while the switch is off or the host was just added.
    state: Option<remote::State>,
    busy: bool,
    failure: Option<String>,
    /// Other users an agent runs as in a WSL distribution (issue #657).
    #[serde(skip_serializing_if = "Vec::is_empty")]
    users: Vec<String>,
}

/// The WSL distributions to add (issue #657): none when WSL isn't installed.
#[tauri::command]
pub async fn sessions_wsl_list() -> Vec<super::wsl::Distribution> {
    tauri::async_runtime::spawn_blocking(super::wsl::installed)
        .await
        .unwrap_or_default()
}

#[tauri::command]
pub fn sessions_remote_hosts_status(
    service: tauri::State<'_, Shared>,
    hosts: Vec<String>,
) -> Vec<RemoteHostStatus> {
    service.remote_statuses(&hosts)
}

/// Adds the island's hooks to a host's Claude Code settings, or takes them out.
#[tauri::command]
pub async fn sessions_remote_hosts_change(
    service: tauri::State<'_, Shared>,
    alias: String,
    install: bool,
) -> Result<(), String> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || service.change_remote_hooks(&alias, install))
        .await
        .map_err(|e| e.to_string())?
}

/// The running containers to pick from (issue #330).
#[tauri::command]
pub async fn sessions_containers_list() -> Result<Vec<containers::Info>, String> {
    tauri::async_runtime::spawn_blocking(|| {
        containers::Engine::find()
            .ok_or_else(|| remote::NO_ENGINE.to_string())?
            .running()
    })
    .await
    .map_err(|e| e.to_string())?
}

/// Sets a container up or takes Openbar out of it; the container's ID on a
/// setup, which Settings keeps to tell a rebuilt one.
#[tauri::command]
pub async fn sessions_containers_change(
    service: tauri::State<'_, Shared>,
    alias: String,
    install: bool,
) -> Result<Option<String>, String> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        service.change_remote_hooks(&alias, install)?;
        let inner = service.inner.lock().unwrap();
        Ok(inner
            .remote
            .links
            .get(&alias)
            .and_then(|l| l.container())
            .map(|(_, found)| found.id)
            .filter(|_| install))
    })
    .await
    .map_err(|e| e.to_string())?
}

/// A link's state in a word or two, for the log; why it is down, too.
fn state_kind(state: &remote::State) -> String {
    match state {
        remote::State::Connecting => "connecting".into(),
        remote::State::Connected { .. } => "connected".into(),
        remote::State::Disconnected { reason } => format!("disconnected: {reason}"),
        remote::State::NotRunning { .. } => "not running".into(),
        remote::State::Resting { .. } => "no session there, let go".into(),
    }
}

pub type Shared = Arc<Service>;

/// The data folder a MiniMax process keeps: its own `MINIMAX_DATA_DIR` when
/// it was started with one, else the island's reading of it (#320).
fn minimax_folder(pid: i32) -> PathBuf {
    let home = hooks::installer::home_dir().unwrap_or_default();
    let values = if pid > 1 {
        hosts::process::environment_values(pid as u32, &["MINIMAX_DATA_DIR", "MAVIS_DATA_DIR"])
    } else {
        Default::default()
    };
    if values.is_empty() {
        return super::minimax::folder(&home);
    }
    let find = |name: &str| {
        values
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(name))
            .map(|(_, v)| v.as_str())
    };
    super::minimax::folder_from(&home, find("MINIMAX_DATA_DIR"), find("MAVIS_DATA_DIR"))
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UiDecision {
    Allow,
    Always,
    Deny,
}

/// The Allow all click an allow came with (#281).
#[derive(Deserialize)]
pub struct BatchClick {
    pub id: String,
    /// The session's name as the row showed it.
    #[serde(default)]
    pub session: Option<String>,
}

#[derive(Deserialize)]
#[serde(untagged)]
pub enum UiAnswer {
    One(String),
    Many(Vec<String>),
}

#[tauri::command]
#[allow(clippy::too_many_arguments)]
pub fn sessions_decide(
    app: AppHandle<Wry>,
    service: tauri::State<'_, Shared>,
    session_id: String,
    request_id: String,
    decision: UiDecision,
    plan_mode: Option<PlanMode>,
    revision: Option<String>,
    inspection_token: Option<String>,
    batch: Option<BatchClick>,
) -> bool {
    // Allow all names its click (#281): what the island showed of the ask is
    // kept once the agent took the allow.
    let batched = match (&decision, &plan_mode, batch) {
        (UiDecision::Allow, None, Some(click))
            if !click.id.is_empty() && session_id != sample::ID =>
        {
            service
                .batch_entry(&click.id, &session_id, &request_id)
                .map(|mut entry| {
                    // The name the row showed, the person's own if they renamed it.
                    if let Some(name) = click.session.filter(|n| !n.trim().is_empty()) {
                        entry.session = name;
                    }
                    entry
                })
        }
        _ => None,
    };
    let decision = match (decision, plan_mode) {
        (UiDecision::Allow, Some(mode)) => Decision::ApprovePlan(mode),
        (UiDecision::Allow, None) => Decision::Allow,
        (UiDecision::Always, _) => Decision::AllowAlways,
        (UiDecision::Deny, _) => Decision::Deny,
    };
    if session_id == sample::ID {
        return Service::answer_sample(
            service.inner(),
            &request_id,
            !matches!(decision, Decision::Deny),
        );
    }
    let answered = service.answer_inspected(
        &session_id,
        &request_id,
        decision,
        revision.as_deref(),
        inspection_token.as_deref(),
        Origin::Island,
    );
    if let (true, Some(entry)) = (answered, batched) {
        super::batch_log::LOG.record(entry);
        let _ = app.emit(super::batch_log::CHANGED, ());
    }
    answered
}

/// The asks Allow all answered, newest first (#281).
#[tauri::command]
pub fn sessions_batch_approvals() -> Vec<super::batch_log::Entry> {
    super::batch_log::LOG.entries()
}

#[tauri::command]
pub fn sessions_clear_batch_approvals(app: AppHandle<Wry>) {
    super::batch_log::LOG.clear();
    let _ = app.emit(super::batch_log::CHANGED, ());
}

impl Service {
    /// The ask as the island last showed it, for Allow all's list.
    fn batch_entry(
        &self,
        batch: &str,
        session: &str,
        request: &str,
    ) -> Option<super::batch_log::Entry> {
        let inner = self.inner.lock().unwrap();
        let shown = inner.sessions.iter().find(|s| s.id == session)?;
        let ask = shown
            .permission
            .iter()
            .chain(&shown.later_asks)
            .find(|p| p.request_id == request)?;
        Some(super::batch_log::Entry::of(batch, shown, ask, now()))
    }
}

/// Fetch only the authoritative pending request, never text supplied by the frontend.
#[tauri::command]
pub fn sessions_inspect_command(
    service: tauri::State<'_, Shared>,
    session_id: String,
    request_id: String,
    revision: String,
) -> Option<super::inspection::Inspection> {
    if let Some(codex) = service.codex_owner(&session_id) {
        return codex.inspect(&session_id, &request_id, &revision);
    }
    let mut inner = service.inner.lock().unwrap();
    let p = if inner.hook_agents.owns(&session_id) {
        inner.hook_agents.entry(&session_id)?.permission.clone()?
    } else {
        inner
            .engine
            .permission_by_id(&session_id, &request_id)?
            .clone()
    };
    if p.request_id != request_id {
        return None;
    }
    inner.inspection.open(&session_id, &p, &revision)
}

#[tauri::command]
pub fn sessions_close_inspection(service: tauri::State<'_, Shared>, token: String) {
    for codex in service.codex_clients() {
        codex.close_inspection(&token);
    }
    service.inner.lock().unwrap().inspection.close(&token);
}

// MARK: Sample request (#168)

impl Service {
    /// Shows a made-up permission request in the island, the way a real
    /// one arrives, so onboarding can show what will happen before any
    /// agent asks. Answering it goes nowhere.
    fn show_sample(&self) {
        let mut inner = self.inner.lock().unwrap();
        let t = now();
        inner.sample_round += 1;
        let home = hooks::installer::home_dir()
            .map(|h| h.to_string_lossy().into_owned())
            .unwrap_or_default();
        let session = sample::waiting(inner.sample_round, &home, t);
        inner.sample_events.push(SessionEvent::NeedsPermission {
            id: session.id.clone(),
            tool: "Bash".to_owned(),
        });
        inner.sample = Some(session);
        self.publish(&mut inner, t);
    }

    fn dismiss_sample(&self) {
        let mut inner = self.inner.lock().unwrap();
        if inner.sample.take().is_some() {
            inner.sample_round += 1;
            self.publish(&mut inner, now());
        }
    }

    /// The sample plays out the answer: an allowed command runs a moment
    /// and finishes, a denied one stops, then the sample leaves.
    fn answer_sample(service: &Shared, request: &str, allowed: bool) -> bool {
        let round = {
            let mut inner = service.inner.lock().unwrap();
            let Some(session) = inner.sample.take().filter(|s| {
                s.permission
                    .as_ref()
                    .is_some_and(|p| p.request_id == request)
            }) else {
                return false;
            };
            let t = now();
            inner.sample = Some(sample::answered(session, allowed, t));
            service.publish(&mut inner, t);
            inner.sample_round
        };
        let _ = service.app.emit("sessions://sample-answered", allowed);
        let later = move |delay: f64, service: Shared, change: fn(&mut Inner, Time)| {
            thread::spawn(move || {
                thread::sleep(Duration::from_secs_f64(delay));
                let mut inner = service.inner.lock().unwrap();
                if inner.sample_round != round || inner.sample.is_none() {
                    return;
                }
                let t = now();
                change(&mut inner, t);
                service.publish(&mut inner, t);
            });
        };
        if allowed {
            later(1.6, service.clone(), |inner, t| {
                if let Some(running) = inner.sample.take() {
                    let done = sample::finished(running, t);
                    inner.sample_events.push(SessionEvent::Finished {
                        id: done.id.clone(),
                        duration: Some(2.0),
                    });
                    inner.sample = Some(done);
                }
            });
        }
        later(
            if allowed { 7.0 } else { 2.5 },
            service.clone(),
            |inner, _| {
                inner.sample = None;
            },
        );
        true
    }
}

#[tauri::command]
pub fn sessions_show_sample(service: tauri::State<'_, Shared>) -> bool {
    service.show_sample();
    true
}

#[tauri::command]
pub fn sessions_dismiss_sample(service: tauri::State<'_, Shared>) {
    service.dismiss_sample();
}

/// Mute or hide a session (`mode` "mute" or "hide"), or with none let it be heard again.
#[tauri::command]
pub fn sessions_quiet(
    service: tauri::State<'_, Shared>,
    session_id: String,
    mode: Option<super::quiet::Mode>,
) {
    service.set_quiet(&session_id, mode);
}

#[tauri::command]
pub fn sessions_answer(
    service: tauri::State<'_, Shared>,
    session_id: String,
    request_id: String,
    answers: BTreeMap<String, UiAnswer>,
) -> bool {
    let answers = answers
        .into_iter()
        .map(|(q, a)| {
            let list = match a {
                UiAnswer::One(s) => vec![hook_message::clipped_utf16(
                    &s,
                    models::Question::OWN_ANSWER_LIMIT,
                )],
                UiAnswer::Many(v) => v
                    .into_iter()
                    .map(|s| hook_message::clipped_utf16(&s, models::Question::OWN_ANSWER_LIMIT))
                    .collect(),
            };
            (q, list)
        })
        .filter(|(_, list)| !list.is_empty())
        .collect();
    service.answer(&session_id, &request_id, Decision::Answer(answers))
}

#[tauri::command]
pub fn sessions_acknowledge(service: tauri::State<'_, Shared>, session_id: String) {
    service.acknowledge(&session_id);
}

/// How long a model catalog read is kept before the folder is read again.
const CATALOG_FRESH: Time = 60.0;

/// A model's context window, from the model catalog Claude Code keeps in the
/// config folder the session runs under (the default one when it names none).
fn context_window(inner: &mut Inner, home: Option<&str>, model: &str, t: Time) -> Option<i64> {
    let key = home.unwrap_or_default().to_owned();
    let stale = inner
        .context_catalogs
        .get(&key)
        .is_none_or(|(read, _)| t - read > CATALOG_FRESH);
    if stale {
        let folder = home
            .map(std::path::PathBuf::from)
            .or_else(|| hooks::installer::home_dir().map(|h| h.join(".claude")));
        let files: Vec<Vec<u8>> = folder
            .and_then(|f| std::fs::read_dir(f.join("cache").join("model-catalog")).ok())
            .into_iter()
            .flatten()
            .flatten()
            .map(|entry| entry.path())
            .filter(|path| path.extension().is_some_and(|e| e == "json"))
            .filter_map(|path| std::fs::read(path).ok())
            .collect();
        inner
            .context_catalogs
            .insert(key.clone(), (t, background::claude_catalog(&files)));
    }
    inner
        .context_catalogs
        .get(&key)
        .and_then(|(_, catalog)| catalog.as_ref())
        .and_then(|catalog| catalog.window_of(model))
}

/// Why the island can't stop a session's turn (#309). Escape interrupts a
/// Claude Code turn, so it goes only to one that is working, never while a
/// dialog waits (there it would answer the dialog, which is Deny's job), and
/// only where the island can press keys, or in an agent chat of Orca's, which
/// Orca stops (#630).
fn stop_refusal(session: &Session, asking: bool, stops: bool) -> Option<&'static str> {
    if session.provider != models::Provider::Claude
        || session.remote.is_some()
        || session.background.is_some()
        || session.pid <= 1
    {
        return Some("unreachable");
    }
    if session.phase.is_waiting() || session.waiting_for.is_some() || asking {
        return Some("waiting");
    }
    if !session.phase.is_working() {
        return Some("idle");
    }
    (!stops).then_some("unreachable")
}

/// The process and terminal to press Escape in, or why not.
fn stop_target(inner: &Inner, session: &Session) -> Result<(i32, Located), &'static str> {
    let asking = inner.engine.permission(&session.id).is_some()
        || inner.pending.values().any(|p| p.session == session.id);
    let located = inner.hosts.get(&session.pid);
    match stop_refusal(
        session,
        asking,
        located.is_some_and(|l| hosts::stops(&l.host)),
    ) {
        None => located
            .map(|l| (session.pid, l.clone()))
            .ok_or("unreachable"),
        Some(why) => Err(why),
    }
}

/// Whether a session's mode can be cycled from the phone (#497): Shift+Tab
/// pressed alone in its terminal, and its screen read after every press.
fn mode_cycles(host: &hosts::Host) -> bool {
    // Shift+Tab only where a key goes alone and the screen is read after it:
    // the rule the Mac's PhoneModeSwitch.cycles follows too. Linux's
    // Alacritty and Warp take keys, but their screens aren't read.
    hosts::takes_keys(host) && super::aider::reads_screen(host)
}

/// Waits up to 3 s for the registry to show the session at rest after a
/// stop, its input free: never into a dialog that opened meanwhile.
fn rests(pid: i32, session: &str) -> bool {
    let Some(home) = hooks::installer::home_dir() else {
        return false;
    };
    for _ in 0..20 {
        let fresh = registry::scan(&registry_files(&home), pid_domains(), process_start);
        let record = fresh.records.iter().find(|r| r.pid == pid);
        // Gone from the registry, rather than caught mid-rewrite: nothing to wait for.
        if record.is_none() && !fresh.unreadable.contains(&pid) {
            return false;
        }
        if let Some(rests) = rest_of(
            record.is_some(),
            record.is_some_and(|r| r.session_id == session),
            record.and_then(|r| r.status),
        ) {
            return rests;
        }
        std::thread::sleep(std::time::Duration::from_millis(150));
    }
    false
}

/// Whether a stop's wait for the session to rest goes on (None), or ends
/// with its input free (true) or not to be touched (false): a dialog that
/// opened, another session in its place, or a status not known. A record
/// not read, as one caught mid-rewrite, is waited for. As the Mac's
/// `ClaudeSessionStop.rests`.
fn rest_of(
    found: bool,
    same_session: bool,
    status: Option<models::RegistryStatus>,
) -> Option<bool> {
    if !found {
        return None;
    }
    if !same_session {
        return Some(false);
    }
    match status {
        Some(models::RegistryStatus::Busy) => None,
        Some(models::RegistryStatus::Idle | models::RegistryStatus::Shell) => Some(true),
        _ => Some(false),
    }
}

/// What a transcript gained since it was `since` bytes long, at most 64 KB;
/// nothing when its length before wasn't known.
fn written_since(path: Option<&Path>, since: Option<u64>) -> String {
    let (Some(since), Some(mut file)) = (since, path.and_then(|p| File::open(p).ok())) else {
        return String::new();
    };
    let mut bytes = Vec::new();
    if file.seek(SeekFrom::Start(since)).is_err()
        || file.take(64 * 1024).read_to_end(&mut bytes).is_err()
    {
        return String::new();
    }
    String::from_utf8_lossy(&bytes).into_owned()
}

/// Whether what Claude Code wrote after a stop shows it took the turn back
/// as interrupted: then the prompt didn't go back to its input.
fn interrupted(written: &str) -> bool {
    written.contains("[Request interrupted by user")
}

/// How many times Ctrl-U clears the prompt Escape put back in Claude Code's
/// input when the turn it stopped was never answered, so the next reply
/// isn't typed after it: a press clears a row, as wrapped on screen, a line
/// break takes a press of its own, and a press with nothing left clears
/// nothing. Rows are counted 20 columns wide, narrower than a pane Claude
/// Code is usable in, with two presses to spare; words not known count as
/// 40. As `ClaudeSessionStop.clearRestored`.
fn clear_restored(prompt: &str) -> u32 {
    let presses = if prompt.is_empty() {
        40
    } else {
        let lines = prompt.split('\n');
        // A line break takes a press of its own.
        let breaks = lines.clone().count() as u32 - 1;
        lines
            .map(|line| (line.chars().count() as u32).div_ceil(20).max(1))
            .sum::<u32>()
            + breaks
            + 2
    };
    presses.min(400)
}

/// Why `/compact` can't be typed into a session: the ways a reply reaches
/// it, while it isn't working (#309).
fn compact_refusal(session: &Session, asking: bool) -> Option<&'static str> {
    if session.provider != models::Provider::Claude || session.remote.is_some() {
        return Some("unreachable");
    }
    if session.phase.is_active() {
        return Some("working");
    }
    if !models::can_reply(session) {
        return Some("unreachable");
    }
    asking.then_some("waiting")
}

/// Why the phone can't type a command (`/compact`, `/model`, `/plan`) into
/// a session now (#497): Compact's rules, but a session waiting on the
/// person says so, where the island would just grey the button.
fn phone_refusal(session: &Session, asking: bool) -> Option<&'static str> {
    let refusal = compact_refusal(session, asking);
    let waits = session.phase.is_waiting()
        || session.waiting_for.is_some()
        || session.permission.is_some()
        || asking;
    if refusal == Some("unreachable")
        && session.provider == models::Provider::Claude
        && session.remote.is_none()
        && waits
    {
        Some("waiting")
    } else {
        refusal
    }
}

fn compact_target(inner: &Inner, session: &Session) -> Result<(), &'static str> {
    let asking = inner.engine.permission(&session.id).is_some()
        || inner.pending.values().any(|p| p.session == session.id);
    compact_refusal(session, asking).map_or(Ok(()), Err)
}

/// Why Codex refused a reply: "waiting" while the session waits on a
/// prompt, otherwise "unreachable" (Codex went away, or the thread did).
fn codex_refusal(sessions: &[Session], session: &str) -> &'static str {
    let waiting = sessions
        .iter()
        .find(|s| s.id == session)
        .is_some_and(|s| s.phase.is_waiting() || s.waiting_for.is_some());
    if waiting { "waiting" } else { "unreachable" }
}

/// The session page a page shows (None for the list), so Codex keeps that
/// thread joined and the snapshots carry that session's conversation.
#[tauri::command]
pub fn sessions_focus(
    webview: tauri::Webview,
    service: tauri::State<'_, Shared>,
    session_id: Option<String>,
) {
    super::running::focus(session_id.as_deref());
    for codex in service.codex_clients() {
        codex.focus(session_id.as_deref());
    }
    service.show_chat(webview.label(), session_id.as_deref());
}

/// Notes the session `page` shows (None: its list); true when that changed.
fn note_page(pages: &mut HashMap<String, String>, page: &str, session: Option<&str>) -> bool {
    match session {
        Some(id) => pages.insert(page.to_owned(), id.to_owned()).as_deref() != Some(id),
        None => pages.remove(page).is_some(),
    }
}

/// The sessions the pages still open show, forgetting the pages that closed.
fn shown_by(pages: &mut HashMap<String, String>, open: impl Fn(&str) -> bool) -> HashSet<String> {
    pages.retain(|page, _| open(page));
    pages.values().cloned().collect()
}

/// Takes out the conversation of each session no page has open, to be put
/// back by `restore_chats` once the snapshot is out.
fn hold_chats(sessions: &mut [Session], shown: &HashSet<String>) -> Vec<(usize, Vec<ChatMessage>)> {
    sessions
        .iter_mut()
        .enumerate()
        .filter(|(_, s)| !s.chat.is_empty() && !shown.contains(&s.id))
        .map(|(i, s)| (i, std::mem::take(&mut s.chat)))
        .collect()
}

fn restore_chats(sessions: &mut [Session], held: Vec<(usize, Vec<ChatMessage>)>) {
    for (i, chat) in held {
        if let Some(session) = sessions.get_mut(i) {
            session.chat = chat;
        }
    }
}

/// Why the last change to each agent's hooks failed, for Settings.
static AGENT_HOOK_FAILURES: Mutex<BTreeMap<&'static str, String>> = Mutex::new(BTreeMap::new());
/// One sync at a time: the ticker's and a switch's may meet.
static AGENT_HOOK_SYNC: Mutex<()> = Mutex::new(());

/// Keeps every agent's hooks in step, with no button to press
/// (ClaudeSessionService.syncAgentHooks). Hooks the island put in that
/// someone took out come back only while "Put lost hooks back" is on, hooks
/// changed by hand are the person's, and an agent the person pressed Remove
/// for on the Hooks page is left as it is (#236).
pub(crate) fn sync_agent_hooks(hidden: &HashSet<models::Provider>) {
    use crate::diagnostics::hook_records::{self, State as Derived};
    let _one = AGENT_HOOK_SYNC.lock().unwrap();
    let (Some(home), Ok(exe)) = (hooks::installer::home_dir(), hooks::current_program()) else {
        return;
    };
    let endpoint = hooks::transport::endpoint(hooks::APP_ID);
    let (found, states) = read_agent_hooks(&home, &exe, &endpoint);
    let opted_out = hooks::page::opted_out_agents(&hooks::page::opt_out());
    let (install, remove) = hook_agents::installer::plan_with(
        &found,
        hidden,
        |p| states.get(&p).copied().unwrap_or(Derived::Missing),
        &opted_out,
        hooks::page::settings().auto_repair,
    );
    // Hooks someone took out come back a few times a run at most, and are said once.
    let lost = |p: &models::Provider| states.get(p) == Some(&Derived::RemovedByHand);
    let install: Vec<models::Provider> = install
        .into_iter()
        .filter(|p| !lost(p) || hooks::page_service::note_repair(&hook_records::agent_id(*p)))
        .collect();
    let mut put_back = Vec::new();
    for (provider, on) in install
        .into_iter()
        .map(|p| (p, true))
        .chain(remove.into_iter().map(|p| (p, false)))
    {
        let result = change_agent_hooks(provider, on, &home, &exe, &endpoint);
        if on && result.is_ok() && lost(&provider) {
            put_back.push(hooks::page::display_name(provider).to_owned());
        }
        let mut failures = AGENT_HOOK_FAILURES.lock().unwrap();
        match result {
            Ok(()) => failures.remove(provider.key()),
            Err(e) => failures.insert(provider.key(), e),
        };
    }
    hooks::page_service::announce(&put_back);
}

type AgentHookStates = HashMap<models::Provider, crate::diagnostics::hook_records::State>;

/// The hook agents found, and what each one's hooks are.
fn read_agent_hooks(
    home: &Path,
    exe: &Path,
    endpoint: &str,
) -> (Vec<models::Provider>, AgentHookStates) {
    use crate::diagnostics::hook_records;
    let found = models::Provider::INSTALLED_AGENTS
        .into_iter()
        .filter(|p| hook_agents::installer::is_present(*p, home))
        .collect();
    let records = hook_records::all();
    let states = models::Provider::INSTALLED_AGENTS
        .into_iter()
        .map(|p| {
            let base = hook_agents::installer::state(p, home, exe, endpoint, hooks::APP_ID);
            (
                p,
                hook_records::agent_state(p, base, home, hooks::APP_ID, &records),
            )
        })
        .collect();
    (found, states)
}

/// The agents found that `sync_agent_hooks` leaves without working hooks, for
/// the first run to say so (#614).
pub(crate) fn agents_left_alone(hidden: &HashSet<models::Provider>) -> Vec<models::Provider> {
    let (Some(home), Ok(exe)) = (hooks::installer::home_dir(), hooks::current_program()) else {
        return Vec::new();
    };
    let endpoint = hooks::transport::endpoint(hooks::APP_ID);
    let (found, states) = read_agent_hooks(&home, &exe, &endpoint);
    hook_agents::installer::left_alone(
        &found,
        hidden,
        |p| {
            states
                .get(&p)
                .copied()
                .unwrap_or(crate::diagnostics::hook_records::State::Missing)
        },
        &hooks::page::opted_out_agents(&hooks::page::opt_out()),
        hooks::page::settings().auto_repair,
    )
}

/// One agent's hooks put in or taken out, kept for a diagnostics file
/// (#230): what was written, and a line in the log.
fn change_agent_hooks(
    provider: models::Provider,
    install: bool,
    home: &Path,
    exe: &Path,
    endpoint: &str,
) -> Result<(), String> {
    use crate::diagnostics::{hook_records, log};
    let result = if install {
        hook_agents::installer::install(provider, home, exe, endpoint, hooks::APP_ID)
    } else {
        hook_agents::installer::remove(provider, home, hooks::APP_ID)
    };
    let change = if install { "installed" } else { "removed" };
    match &result {
        Ok(()) => {
            if install {
                hook_records::note_agent(provider, home, hooks::APP_ID);
            } else {
                hook_records::forget(&hook_records::agent_id(provider));
            }
            log::info("hooks", &format!("{} hooks {change}", provider.key()));
        }
        Err(e) => log::error(
            "hooks",
            &format!("{} hooks could not be {change}: {e}", provider.key()),
        ),
    }
    result
}

/// The agents' hook states as last logged, so only a change is written.
static AGENT_HOOK_SUMMARY: Mutex<String> = Mutex::new(String::new());

/// Whether the island hears Codex, in a word, for a diagnostics file (#230).
pub fn codex_status_name(service: &Service) -> &'static str {
    if service.codex().is_some_and(|c| c.connected()) {
        "connected"
    } else if crate::sessions::codex::client::codex_home().is_some_and(|h| h.is_dir()) {
        "notRunning"
    } else {
        "notFound"
    }
}

/// An agent's event as the diagnostics journal keeps it: whose, which
/// session, and its kind with the tool it names.
type HeardEvent = (models::Provider, String, (&'static str, Option<String>));

/// The state a session was last shown in; None when it isn't listed.
/// The request among an agent's events that a plain allow answers: a
/// tool's, never a question (#234).
/// An ask an approval rule answers after it was published (#513).
#[derive(Clone, Debug)]
struct RuledAsk {
    failed: bool,
    at: Time,
}

/// How the island answers an ask by itself: an approval rule's word, or yes
/// to all of a session's (#513, #602).
#[derive(Clone, Debug)]
enum OwnAnswer {
    Rule(super::rules::Outcome),
    Proceed(super::auto_mode::Reason),
}

impl OwnAnswer {
    /// The rules come first, and one that says Ask keeps the card. Then the
    /// no-ask mode and Always proceed, for an agent asked with keys: the
    /// hooks the others hold were answered as they came.
    fn of(
        session: &models::Session,
        ask: &models::Permission,
        ruling: Option<super::rules::Outcome>,
        choices: &super::auto_mode::Settings,
    ) -> Option<Self> {
        match ruling {
            Some(outcome) if outcome.action == super::rules::Action::Ask => None,
            Some(outcome) => Some(Self::Rule(outcome)),
            None if session.provider == models::Provider::Grok && !ask.asks_questions() => choices
                .passes(session.provider, session.auto_mode)
                .map(Self::Proceed),
            None => None,
        }
    }
}

/// Takes out of the snapshot each ask an approval rule allows or denies,
/// before anything shows it, sounds for it or sends it to the phone, and
/// queues its answer. An ask whose answer didn't go (a terminal that takes
/// no keys) keeps its card, which says to answer there.
fn rule_asks(
    ruled: &mut HashMap<String, RuledAsk>,
    queue: &mut Vec<(String, models::Permission, OwnAnswer)>,
    sessions: &mut [models::Session],
    events: &mut Vec<SessionEvent>,
    t: Time,
    decide: impl Fn(&models::Session, &models::Permission) -> Option<OwnAnswer>,
) {
    let mut present: HashSet<String> = HashSet::new();
    for session in sessions.iter_mut() {
        let asks: Vec<models::Permission> = session
            .permission
            .take()
            .into_iter()
            .chain(session.later_asks.drain(..))
            .collect();
        let before = asks.len();
        let mut kept: Vec<models::Permission> = Vec::with_capacity(before);
        for ask in asks {
            present.insert(ask.request_id.clone());
            match ruled.get(&ask.request_id) {
                Some(r) if r.failed => kept.push(ask),
                Some(_) => {}
                None => match decide(session, &ask) {
                    Some(outcome) => {
                        ruled.insert(
                            ask.request_id.clone(),
                            RuledAsk {
                                failed: false,
                                at: t,
                            },
                        );
                        queue.push((session.id.clone(), ask, outcome));
                    }
                    _ => kept.push(ask),
                },
            }
        }
        let removed = kept.len() < before;
        let mut kept = kept.into_iter();
        session.permission = kept.next();
        session.later_asks = kept.collect();
        if removed && session.permission.is_none() {
            if session.phase == models::SessionPhase::WaitingPermission {
                session.phase = models::SessionPhase::RunningTool;
            }
            let id = session.id.clone();
            events.retain(
                |e| !matches!(e, SessionEvent::NeedsPermission { id: of, .. } if *of == id),
            );
        }
    }
    ruled.retain(|request, r| present.contains(request) || t - r.at < 60.0);
}

/// What a held agent hook gets for a tool request the island answers by
/// itself (#234, #513), in each agent's own form; the same as `decide`
/// sends for a request with no questions.
fn agent_reply(provider: models::Provider, decision: &Decision) -> Option<Vec<u8>> {
    match provider {
        models::Provider::Vibe => hook_agents::vibe_reply(decision, &[]),
        models::Provider::Zcode => hook_agents::zcode_reply(decision, None),
        models::Provider::Qoder => super::qoder::reply(decision, None, None, false),
        models::Provider::Traecli => super::trae::reply(decision),
        models::Provider::Qwen => super::qwen::reply(decision),
        models::Provider::Kiro => super::kiro::reply(decision),
        models::Provider::Codebuddy => super::codebuddy::reply(decision),
        models::Provider::Minimax => super::minimax::reply(decision),
        models::Provider::Deepseek => super::deepseek::reply(decision, &[]),
        models::Provider::Commandcode => super::commandcode::reply(decision, &[]),
        models::Provider::Mimo => super::mimo::reply(decision, &[]),
        models::Provider::Kilo => super::kilo::reply(decision, &[]),
        models::Provider::Ohmypi => super::ohmypi::reply(decision, &[]),
        _ => hook_agents::opencode_reply(decision),
    }
}

fn allowable(events: &[hook_agents::AgentEvent], request: &str) -> Option<models::Permission> {
    events.iter().find_map(|event| match &event.kind {
        hook_agents::Kind::Permission(p) | hook_agents::Kind::HeldPermission(p)
            if p.request_id == request && p.questions.is_empty() =>
        {
            Some(p.clone())
        }
        _ => None,
    })
}

/// Types Qwen Code's answer into its dialog: keys one by one, a typed
/// answer pasted and sent with one Return, pauses between questions.
fn press_qwen(
    pid: u32,
    located: &hosts::Located,
    steps: &[super::qwen::Step],
) -> Result<(), hosts::DeliveryError> {
    use super::qwen::Step;
    for step in steps {
        match step {
            Step::Key(key) => hosts::press(pid, located, *key)?,
            Step::Text(text) => hosts::deliver(pid, located, text, &[])?,
            Step::Wait(ms) => std::thread::sleep(std::time::Duration::from_millis(*ms)),
        }
        // Each key in turn, as a person presses them.
        std::thread::sleep(std::time::Duration::from_millis(40));
    }
    Ok(())
}

/// Presses Droid's keys in turn: a dialog a number or Tab moves on from
/// gets a moment to open the next step before the key after it.
fn press_droid(
    pid: u32,
    located: &hosts::Located,
    keys: &[hosts::Key],
) -> Result<(), hosts::DeliveryError> {
    let mut previous: Option<hosts::Key> = None;
    for key in keys {
        let pause = match previous {
            Some(hosts::Key::Digit(_) | hosts::Key::Tab)
                if !matches!(key, hosts::Key::Digit(_) | hosts::Key::Tab) =>
            {
                400
            }
            Some(hosts::Key::Digit(_)) if keys.len() == 2 => 400,
            Some(_) => 60,
            None => 0,
        };
        std::thread::sleep(std::time::Duration::from_millis(pause));
        hosts::press(pid, located, *key)?;
        previous = Some(*key);
    }
    Ok(())
}

/// A Gemini CLI or Copilot CLI dialog the island shows a card for (#417).
#[derive(Clone)]
struct TerminalAsk {
    request: String,
    log: TerminalLog,
    /// When the island heard it asked.
    since: Time,
}

/// The session's log that tells when its dialog was answered in the agent,
/// and Copilot's own id for the request.
#[derive(Clone)]
struct TerminalLog {
    path: PathBuf,
    copilot: Option<String>,
}

/// Gemini CLI and Copilot CLI tell no hook when their dialog is turned down
/// there: their session's log does, and the island's card goes (#417).
fn settle_terminal_asks(inner: &mut Inner, t: Time) {
    let asks: Vec<(String, TerminalAsk)> = inner
        .terminal_asks
        .iter()
        .map(|(id, ask)| (id.clone(), ask.clone()))
        .collect();
    for (id, ask) in asks {
        let TerminalAsk {
            request,
            log,
            since,
        } = ask;
        let TerminalLog { path: log, copilot } = log;
        let Some(entry) = inner.hook_agents.entry(&id).cloned().filter(|e| {
            e.permission
                .as_ref()
                .is_some_and(|p| p.request_id == request)
        }) else {
            inner.terminal_asks.remove(&id);
            continue;
        };
        let lines = super::terminal_approvals::tail(&log, 64 * 1024);
        // Copilot may log its prompt a moment after telling of it; until then
        // no completion can be told to be this prompt's.
        let mut copilot = copilot;
        if entry.provider == models::Provider::Copilot && copilot.is_none() {
            let Some(found) = super::terminal_approvals::copilot_ask(&lines, Some(since)) else {
                continue;
            };
            if let Some(ask) = inner.terminal_asks.get_mut(&id) {
                ask.log.copilot = Some(found.request.clone());
            }
            if found.offers_always {
                inner.hook_agents.offer_always(&id, &request);
            }
            copilot = Some(found.request);
        }
        let Some(settled) =
            super::terminal_approvals::settled(entry.provider, &lines, since, copilot.as_deref())
        else {
            continue;
        };
        inner.terminal_asks.remove(&id);
        let event = |kind| hook_agents::AgentEvent {
            provider: entry.provider,
            session_id: entry.session_id.clone(),
            pid: entry.pid,
            cwd: Some(entry.cwd.clone()),
            date: t,
            kind,
        };
        inner.hook_agents.ingest(
            event(hook_agents::Kind::PermissionSettled(Some(request))),
            t,
        );
        // Turning it down there ends the turn, and no hook says so.
        if settled == super::terminal_approvals::Settled::Denied {
            inner.hook_agents.ingest(
                event(hook_agents::Kind::Stopped {
                    last_text: None,
                    failed: false,
                }),
                t,
            );
        }
    }
}

/// The Gemini CLI release an agent process runs: from the package its
/// script belongs to on Linux, else the installed `gemini`'s (#417).
fn gemini_version(inner: &mut Inner, pid: i32) -> Option<String> {
    if pid > 0
        && let Some(known) = inner.gemini_versions.get(&pid)
    {
        return known.clone();
    }
    let mut version: Option<String> = None;
    #[cfg(target_os = "linux")]
    if pid > 0
        && let Ok(raw) = std::fs::read(format!("/proc/{pid}/cmdline"))
    {
        let arguments: Vec<String> = raw
            .split(|&b| b == 0)
            .filter(|a| !a.is_empty())
            .map(|a| String::from_utf8_lossy(a).into_owned())
            .collect();
        version = super::terminal_approvals::gemini_version(&arguments);
    }
    if version.is_none() {
        version = crate::agent_usage::agent_executable("gemini")
            .and_then(|command| super::terminal_approvals::installed_gemini_version(&command));
    }
    // A version not read yet is looked for again at the next ask.
    if pid > 0 && version.is_some() {
        inner
            .gemini_versions
            .retain(|pid, _| hosts::process::is_running(*pid as u32));
        inner.gemini_versions.insert(pid, version.clone());
    }
    version
}

/// Grok's prompt: Return for the yes it has picked, Ctrl-C for no.
fn grok_keys(decision: &Decision) -> Option<Vec<hosts::Key>> {
    match decision {
        Decision::Allow => Some(vec![hosts::Key::Enter]),
        Decision::Deny => Some(vec![hosts::Key::Interrupt]),
        _ => None,
    }
}

/// Hermes's classic prompt (hermes_cli/cli_modal_mixin.py): Allow once is
/// picked first and Return confirms it; Deny is the last choice but View,
/// which shows a long command whole, and the arrows stop at the ends, so
/// three downs reach it whichever choices are offered. Questions go through
/// its gateway.
pub fn hermes_keys(decision: &Decision, asked: &models::Permission) -> Option<Vec<hosts::Key>> {
    use hosts::Key;
    let asks = !asked.questions.is_empty();
    match decision {
        Decision::Allow if !asks => Some(vec![Key::Enter]),
        Decision::Deny if !asks => Some(vec![Key::Down, Key::Down, Key::Down, Key::Enter]),
        _ => None,
    }
}

/// Whether the person hid this session, one by one or by folder, so the
/// island must not hold a permission for it (#310). A session not listed yet
/// goes by its id and, on this PC, its folder.
fn hidden_session(inner: &Inner, id: &str, cwd: Option<&str>) -> bool {
    use super::quiet::{Mode, folder_mode, rules};
    if let Some(listed) = inner.sessions.iter().find(|s| s.id == id) {
        return listed.quiet.is_some_and(|q| q.mode == Mode::Hide);
    }
    if inner.quiet_marks.get(id) == Some(Mode::Hide) {
        return true;
    }
    let cwd = cwd.or_else(|| inner.engine.record(id).map(|r| r.cwd.as_str()));
    cwd.is_some_and(|cwd| folder_mode(&rules(), cwd, None) == Some(Mode::Hide))
}

/// Lets go of the asks the island still holds for sessions just hidden, one
/// by one or by folder, so none sits out of sight: each terminal's own prompt
/// asks (#310). Dropping a connection unanswered is that hand-back.
fn release_hidden(inner: &mut Inner) {
    let hidden: HashSet<String> = inner
        .sessions
        .iter()
        .filter(|s| s.quiet.is_some_and(|q| q.mode == super::quiet::Mode::Hide))
        .map(|s| s.id.clone())
        .collect();
    if hidden.is_empty() {
        return;
    }
    inner
        .pending
        .retain(|_, held| !hidden.contains(&held.session));
    inner
        .agent_pending
        .retain(|_, held| !hidden.contains(&held.session));
}

fn phase_of(inner: &Inner, id: &str) -> Option<models::SessionPhase> {
    inner.sessions.iter().find(|s| s.id == id).map(|s| s.phase)
}

/// For Settings › Sessions: each hook agent's hooks or plugin.
#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentHooksStatus {
    agent: &'static str,
    state: hook_agents::installer::State,
    present: bool,
    /// For Hermes, once its hooks are in: how many it hasn't been told to
    /// run yet, which it skips (#244).
    #[serde(skip_serializing_if = "Option::is_none")]
    waiting_approval: Option<usize>,
    #[serde(skip_serializing_if = "Option::is_none")]
    failure: Option<String>,
}

#[tauri::command]
pub fn sessions_agent_hooks_status() -> Vec<AgentHooksStatus> {
    let (Some(home), Ok(exe)) = (hooks::installer::home_dir(), hooks::current_program()) else {
        return Vec::new();
    };
    let endpoint = hooks::transport::endpoint(hooks::APP_ID);
    let statuses: Vec<AgentHooksStatus> = models::Provider::INSTALLED_AGENTS
        .iter()
        .map(|&provider| {
            let state =
                hook_agents::installer::state(provider, &home, &exe, &endpoint, hooks::APP_ID);
            AgentHooksStatus {
                agent: provider.key(),
                state,
                present: hook_agents::installer::is_present(provider, &home),
                waiting_approval: (provider == models::Provider::Hermes
                    && state == hook_agents::installer::State::Installed)
                    .then(
                        || match super::hermes::approval(&home, &exe, hooks::APP_ID) {
                            super::hermes::Approval::Approved => 0,
                            super::hermes::Approval::Waiting(n) => n,
                        },
                    ),
                failure: AGENT_HOOK_FAILURES
                    .lock()
                    .unwrap()
                    .get(provider.key())
                    .cloned(),
            }
        })
        .collect();
    let summary = statuses
        .iter()
        .map(|s| {
            format!(
                "{}={:?}{}",
                s.agent,
                s.state,
                if s.present { "" } else { "(absent)" }
            )
        })
        .collect::<Vec<_>>()
        .join(" ");
    let mut last = AGENT_HOOK_SUMMARY.lock().unwrap();
    if *last != summary {
        crate::diagnostics::log::info("hooks", &format!("agent hooks: {summary}"));
        *last = summary;
    }
    statuses
}

#[tauri::command]
pub fn sessions_agent_hooks_install(agent: String, install: bool) -> Result<(), String> {
    let provider = models::Provider::from_key(&agent)
        .filter(|p| p.reports_through_hooks())
        .ok_or("unknown agent")?;
    let home = hooks::installer::home_dir().ok_or("no home folder")?;
    let exe = hooks::current_program()?;
    let endpoint = hooks::transport::endpoint(hooks::APP_ID);
    let result = change_agent_hooks(provider, install, &home, &exe, &endpoint);
    let mut failures = AGENT_HOOK_FAILURES.lock().unwrap();
    match &result {
        Ok(()) => failures.remove(provider.key()),
        Err(e) => failures.insert(provider.key(), e.clone()),
    };
    result
}

/// For Settings › Sessions: whether the island hears Codex.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum CodexStatus {
    Connected,
    /// Installed (its folder exists) but no app-server is running.
    NotRunning,
    NotFound,
}

#[tauri::command]
pub fn sessions_codex_status(service: tauri::State<'_, Shared>) -> CodexStatus {
    if service.codex().is_some_and(|c| c.connected()) {
        CodexStatus::Connected
    } else if crate::sessions::codex::client::codex_home().is_some_and(|h| h.is_dir()) {
        CodexStatus::NotRunning
    } else {
        CodexStatus::NotFound
    }
}

/// What a `claude` command answered, as the failure to show; None when it worked.
fn command_failure(output: Option<background::Output>) -> Option<String> {
    match output {
        Some(output) if output.ok => None,
        Some(output) if !output.error.is_empty() => Some(output.error),
        _ => Some("unavailable".to_owned()),
    }
}

/// `claude stop` or `claude rm` on a background session. What went wrong, if anything.
fn run_on_job(service: &Shared, session: &str, verb: &str) -> Option<String> {
    let Some(details) = service.background_of(session) else {
        return Some("unavailable".to_owned());
    };
    let arguments = [verb.to_owned(), details.job];
    let output = background::claude(
        &arguments,
        details.config_home.as_deref(),
        None,
        Duration::from_secs(15),
    );
    Service::list_background_jobs(service, true);
    command_failure(output)
}

#[tauri::command]
pub async fn sessions_background_stop(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<Option<String>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || run_on_job(&service, &session_id, "stop"))
        .await
        .map_err(|_| ())
}

/// Deletes a background session for good, and the worktree Claude Code made
/// for it. A worktree with changes found nowhere else is kept, and the
/// session with it, unless `anyway` says to lose them.
#[tauri::command]
pub async fn sessions_background_remove(
    service: tauri::State<'_, Shared>,
    session_id: String,
    anyway: Option<bool>,
) -> Result<super::worktree::Removal, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        remove_job(&service, &session_id, anyway.unwrap_or(false))
    })
    .await
    .map_err(|_| ())
}

fn remove_job(service: &Shared, session: &str, anyway: bool) -> super::worktree::Removal {
    use super::worktree::{Removal, discard_changes};
    let Some(details) = service.background_of(session) else {
        return Removal::Failed {
            message: "unavailable".to_owned(),
        };
    };
    let cwd = {
        let inner = service.inner.lock().unwrap();
        inner
            .sessions
            .iter()
            .find(|s| s.id == session)
            .map(|s| s.cwd.clone())
    };
    let outcome = super::worktree::remove_claude_job(
        |arguments| {
            let mut all = vec!["rm".to_owned(), details.job.clone()];
            all.extend_from_slice(arguments);
            background::claude(
                &all,
                details.config_home.as_deref(),
                None,
                Duration::from_secs(15),
            )
        },
        cwd.as_deref().unwrap_or(""),
        anyway,
        discard_changes,
    );
    Service::list_background_jobs(service, true);
    outcome
}

/// Its recent output, read off what `claude logs` prints. None when there is
/// none to read: a stopped session keeps no screen.
#[tauri::command]
pub async fn sessions_background_logs(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<Option<String>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let details = service.background_of(&session_id)?;
        let arguments = ["logs".to_owned(), details.job.clone()];
        let home = details.config_home.as_deref();
        let mut text = background::claude(&arguments, home, None, Duration::from_secs(15))
            .filter(|output| output.ok)
            .map(|output| background::screen_text(&output.out));
        // Its last output may be nothing but a spinner; the screen itself still reads.
        if !details.ended && !text.as_deref().is_some_and(background::is_readable) {
            text = background::screen(&details.job, home).or(text);
        }
        text
    })
    .await
    .map_err(|_| ())
}

#[tauri::command]
pub async fn sessions_recent_folders() -> Result<Vec<background::RecentFolder>, ()> {
    tauri::async_runtime::spawn_blocking(|| {
        let Some(home) = hooks::installer::home_dir() else {
            return Vec::new();
        };
        background::recent_folders(&registry::homes(&home), &home)
    })
    .await
    .map_err(|_| ())
}

#[tauri::command]
pub async fn sessions_pick_folder(app: AppHandle<Wry>) -> Result<Option<String>, ()> {
    tauri::async_runtime::spawn_blocking(move || {
        use tauri::Manager;
        use tauri_plugin_dialog::DialogExt;
        let mut builder = app.dialog().file();
        if let Some(window) = app.get_webview_window(crate::island::LABEL) {
            builder = builder.set_parent(&window);
        }
        builder
            .blocking_pick_folder()
            .and_then(|path| path.into_path().ok())
            .map(|path| path.to_string_lossy().into_owned())
    })
    .await
    .map_err(|_| ())
}

/// The models each agent can start with, for the New session page: the
/// default first (the island words it), then each model.
#[derive(Serialize)]
pub struct NewSessionModels {
    claude: Vec<background::NewSessionModel>,
    codex: Vec<background::NewSessionModel>,
}

#[tauri::command]
pub async fn sessions_new_models(config_home: Option<String>) -> Result<NewSessionModels, ()> {
    tauri::async_runtime::spawn_blocking(move || new_session_models(config_home))
        .await
        .map_err(|_| ())
}

/// The models Grok CLI can start with, as it lists them itself; empty while
/// it isn't here or doesn't say (#602).
#[tauri::command]
pub async fn sessions_grok_models() -> Result<Vec<background::NewSessionModel>, ()> {
    tauri::async_runtime::spawn_blocking(grok_models)
        .await
        .map_err(|_| ())
}

fn grok_models() -> Vec<background::NewSessionModel> {
    crate::agent_usage::grok_models()
        .map(|state| background::grok_models(&state))
        .unwrap_or_default()
}

/// The models one agent can start with, for the phone (#497): New
/// session's list, empty for an agent it offers no models for.
pub(crate) fn phone_models(
    agent: models::Provider,
    config_home: Option<String>,
) -> Vec<background::NewSessionModel> {
    match agent {
        models::Provider::Claude => new_session_models(config_home).claude,
        models::Provider::Codex => new_session_models(None).codex,
        models::Provider::Grok => grok_models(),
        _ => Vec::new(),
    }
}

fn new_session_models(config_home: Option<String>) -> NewSessionModels {
    {
        let claude_folder = config_home
            .map(std::path::PathBuf::from)
            .or_else(|| hooks::installer::home_dir().map(|h| h.join(".claude")));
        let settings = claude_folder
            .as_ref()
            .and_then(|f| std::fs::read(f.join("settings.json")).ok());
        let setting = settings.as_deref().and_then(background::claude_setting);
        let efforts = settings.as_deref().map(background::claude_effort_setting);
        // Claude Code's cached model catalog says what each alias points to.
        let catalogs: Vec<Vec<u8>> = claude_folder
            .and_then(|f| std::fs::read_dir(f.join("cache").join("model-catalog")).ok())
            .into_iter()
            .flatten()
            .flatten()
            .map(|entry| entry.path())
            .filter(|path| path.extension().is_some_and(|e| e == "json"))
            .filter_map(|path| std::fs::read(path).ok())
            .collect();
        let catalog = background::claude_catalog(&catalogs);
        let codex_home = crate::sessions::codex::client::codex_home();
        let cache = codex_home
            .as_ref()
            .and_then(|h| std::fs::read(h.join("models_cache.json")).ok());
        let config = codex_home
            .as_ref()
            .and_then(|h| std::fs::read_to_string(h.join("config.toml")).ok());
        NewSessionModels {
            claude: background::claude_models(
                setting.as_deref(),
                catalog.as_ref(),
                efforts.as_ref(),
            ),
            codex: background::codex_models(cache.as_deref(), config.as_deref()),
        }
    }
}

/// Starts Claude Code, Codex or another agent in a folder, in the background
/// or in the person's terminal, with a model or the agent's default, and an
/// effort or the model's default (Claude Code and Codex only, #289). While
/// another agent uses the folder, the session gets a git worktree of its own
/// (#686), unless `same_folder` says to share it. A setup command the person
/// set for the repository runs in it first, on a row of the Scheduled list
/// (#639). "notTrusted", "needsPrompt", "codexNotStarted", "unavailable",
/// "worktreeFailed[: what git said]" or the agent's own words when it didn't
/// start.
#[tauri::command]
#[allow(clippy::too_many_arguments)]
pub async fn sessions_start(
    service: tauri::State<'_, Shared>,
    folder: String,
    config_home: Option<String>,
    prompt: String,
    background: bool,
    agent: Option<String>,
    model: Option<String>,
    effort: Option<String>,
    same_folder: Option<bool>,
    safe_commands: Option<Vec<String>>,
    images: Option<Vec<String>>,
) -> Result<Option<String>, ()> {
    let service = service.inner().clone();
    let request = super::scheduled::StartRequest {
        folder,
        config_home,
        prompt,
        background,
        agent,
        model,
        effort,
        same_folder: same_folder.unwrap_or(false),
        safe_commands: safe_commands.unwrap_or_default(),
        from_phone: false,
    };
    let images = images.unwrap_or_default();
    tauri::async_runtime::spawn_blocking(move || {
        super::attachments::keep_longer(&images);
        match begin_session(&service, request, &images, None) {
            Begun::Failed(why) => Some(why),
            Begun::Started | Begun::SettingUp => None,
        }
    })
    .await
    .map_err(|_| ())
}

/// Starts a session from the phone, in a terminal, its first prompt with the
/// pictures sent with it (#597): None once started, else why not.
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub(crate) fn phone_start(
    service: &Shared,
    folder: &background::RecentFolder,
    agent: models::Provider,
    prompt: &str,
    images: &[String],
    model: Option<&str>,
    effort: Option<&str>,
) -> Option<String> {
    let request = super::scheduled::StartRequest {
        folder: folder.path.clone(),
        config_home: folder.config_home.clone(),
        prompt: prompt.to_owned(),
        background: false,
        agent: Some(agent.key().to_owned()),
        model: model.map(str::to_owned),
        effort: effort.map(str::to_owned),
        same_folder: false,
        safe_commands: Vec::new(),
        from_phone: true,
    };
    match begin_session(service, request, images, None) {
        Begun::Failed(why) => Some(why),
        Begun::Started | Begun::SettingUp => None,
    }
}

/// How starting a session went.
enum Begun {
    Started,
    /// Its worktree is made and the setup command runs, or needs a look,
    /// first: its row in the Scheduled list has the rest.
    SettingUp,
    Failed(String),
}

/// Openbar's folder for what the sessions keep.
fn sessions_folder(service: &Shared) -> Option<std::path::PathBuf> {
    let dir = service.app.path().app_config_dir().ok()?;
    Some(dir.join("sessions"))
}

/// Starts the scheduled session `id`, in its worktree when a setup already
/// made one (#639), and says on its row how that went. None once it started
/// or is being set up, else why not.
fn start_scheduled(
    service: &Shared,
    id: &str,
    request: super::scheduled::StartRequest,
) -> Option<String> {
    let made = {
        let inner = service.inner.lock().unwrap();
        inner.schedule.start(id).and_then(|s| s.setup.clone())
    };
    // The pictures New session was given, which waited for the setup.
    let images = made.as_ref().map(|s| s.images.clone()).unwrap_or_default();
    super::attachments::keep_longer(&images);
    let made = made.filter(|setup| Path::new(&setup.folder).is_dir());
    let begun = match made {
        Some(setup) => match launch_session(service, request, &images, Some(&setup)) {
            None => Begun::Started,
            Some(why) => Begun::Failed(why),
        },
        None => begin_session(service, request, &images, Some(id)),
    };
    let failure = match begun {
        Begun::Started => None,
        Begun::Failed(why) => Some(why),
        Begun::SettingUp => return None,
    };
    let mut inner = service.inner.lock().unwrap();
    inner.schedule.started(id, failure.clone());
    service.publish(&mut inner, now());
    failure
}

/// Starts a session as New session asked, now or at its scheduled time
/// (#512, `row`): in the folder picked, or, while another agent uses that
/// checkout, in a worktree made for it first (#686), with the ignored files
/// copied and the setup command run (#639).
fn begin_session(
    service: &Shared,
    request: super::scheduled::StartRequest,
    images: &[String],
    row: Option<&str>,
) -> Begun {
    use super::{apart, worktree, worktree_setup};
    // Said before a worktree is made for nothing.
    if needs_prompt(&request, images) {
        return Begun::Failed("needsPrompt".to_owned());
    }
    let launched = |setup: Option<&super::scheduled::Setup>| match launch_session(
        service,
        request.clone(),
        images,
        setup,
    ) {
        None => Begun::Started,
        Some(why) => Begun::Failed(why),
    };
    let agent = request.agent.as_deref();
    let agent = agent
        .and_then(models::Provider::from_key)
        .unwrap_or(models::Provider::Claude);
    let seats = || apart::seats(&service.inner.lock().unwrap().sessions);
    let root = match apart::place(&request.folder, agent, request.same_folder, seats) {
        apart::Place::Worktree(root) => root,
        apart::Place::Folder(held) => {
            let begun = launched(None);
            if matches!(begun, Begun::Failed(_)) {
                apart::release(held);
            }
            return begun;
        }
    };
    let set = sessions_folder(service)
        .map(|folder| worktree_setup::settings(&folder, &root))
        .unwrap_or_default();
    let name = worktree::reserve_name(None, request.prompt.trim(), &root);
    let claude = agent == models::Provider::Claude;
    let own = !set.copy.is_empty() || !set.command.is_empty();
    let claudes = if claude {
        worktree_setup::claude_worktrees(request.config_home.as_deref(), &root)
    } else {
        Default::default()
    };
    // Claude Code makes its own and copies `.worktreeinclude` into it.
    if claudes.hook || (claudes.shaped && !own) {
        worktree::exclude_worktrees(&root);
        return launched(Some(&super::scheduled::Setup {
            name,
            folder: request.folder.clone(),
            claude: true,
            ..Default::default()
        }));
    }
    let made = if claude {
        worktree::create_for_claude(&root, &name)
    } else {
        worktree::create(&root, &name)
    };
    let path = match made {
        Ok(path) => path,
        Err(said) if said.is_empty() => return Begun::Failed("worktreeFailed".to_owned()),
        Err(said) => return Begun::Failed(format!("worktreeFailed: {said}")),
    };
    // Not every folder picked is in the commit the worktree starts from.
    let inside = worktree::inside(&path, &request.folder, &root);
    let setup = super::scheduled::Setup {
        name: worktree::last_part(&path).unwrap_or(name),
        folder: if Path::new(&inside).is_dir() {
            inside
        } else {
            path.clone()
        },
        base: worktree::head(&path).unwrap_or_default(),
        worktree: path,
        claude,
        command: set.command.clone(),
        images: images.to_vec(),
        began: now(),
        ..Default::default()
    };
    let setup = with_files(setup, &root, &set.copy);
    if setup.command.is_empty() && (setup.missed.is_empty() || request.from_phone) {
        let begun = launched(Some(&setup));
        if matches!(begun, Begun::Failed(_)) {
            worktree::take_back(&setup.worktree, &setup.base);
        }
        return begun;
    }
    show_setup(service, row, request, setup);
    Begun::SettingUp
}

/// Puts a worktree just made on its row, `row` or a new one, and runs its
/// setup command, unless a file couldn't be copied: that asks first, but
/// from the phone there is nobody at the row to ask.
fn show_setup(
    service: &Shared,
    row: Option<&str>,
    request: super::scheduled::StartRequest,
    setup: super::scheduled::Setup,
) {
    let stop = Arc::new(AtomicBool::new(false));
    let reason = (!setup.missed.is_empty() && !request.from_phone).then_some("copy");
    let id = {
        let mut inner = service.inner.lock().unwrap();
        let t = now();
        let id = inner
            .schedule
            .set_up(row, request.clone(), setup.clone(), reason, t);
        if reason.is_none() {
            inner.setups.insert(id.clone(), stop.clone());
        }
        service.publish(&mut inner, t);
        id
    };
    if reason.is_none() {
        run_setup(service, id, request, setup, stop);
    }
}

/// Copies the repository's ignored files into a worktree just made, and
/// notes what came along.
fn with_files(
    mut setup: super::scheduled::Setup,
    root: &str,
    own: &[String],
) -> super::scheduled::Setup {
    use super::worktree_setup;
    /// How many names the row keeps: enough to read.
    const NAMES: usize = 20;
    let files = worktree_setup::to_copy(root, own);
    let went = worktree_setup::copy(root, &setup.worktree, &files);
    if !files.is_empty() {
        crate::diagnostics::log::info(
            "sessions",
            &format!(
                "worktree files: {} copied, {} not",
                went.copied.len(),
                went.missed.len()
            ),
        );
    }
    // A second try finds the first one's files there already.
    setup.copied_count += went.copied.len();
    setup.copied.extend(went.copied);
    setup.copied.truncate(NAMES);
    setup.missed = went.missed.into_iter().take(NAMES).collect();
    setup
}

/// Runs the setup command of the start `id` on a thread of its own, its
/// output on the row, then starts the session or leaves the row asking.
fn run_setup(
    service: &Shared,
    id: String,
    request: super::scheduled::StartRequest,
    setup: super::scheduled::Setup,
    stop: Arc<AtomicBool>,
) {
    use super::{worktree, worktree_setup};
    let service = service.clone();
    thread::spawn(move || {
        let root = worktree::repository_of(&setup.worktree).to_owned();
        let ending = if setup.command.is_empty() {
            worktree_setup::Ending::Exited(Some(0))
        } else {
            worktree_setup::run(&setup.command, &root, &setup.worktree, &stop, |output| {
                let mut inner = service.inner.lock().unwrap();
                inner.schedule.setup_said(&id, output);
                service.publish(&mut inner, now());
            })
        };
        crate::diagnostics::log::info("sessions", &format!("worktree setup: {ending:?}"));
        let (code, failure) = match ending {
            worktree_setup::Ending::Exited(code) => (code, None),
            worktree_setup::Ending::NotRun => (None, Some("notRun")),
            worktree_setup::Ending::Stopped => (None, Some("interrupted")),
        };
        let listed = {
            let mut inner = service.inner.lock().unwrap();
            inner.setups.remove(&id);
            let listed = inner.schedule.setup_ended(&id, code, failure);
            service.publish(&mut inner, now());
            listed
        };
        if !listed {
            // Cancelled: nothing began in it.
            worktree::take_back(&setup.worktree, &setup.base);
        } else if ending.ok() {
            start_scheduled(&service, &id, request);
        } else if request.from_phone && !matches!(ending, worktree_setup::Ending::Stopped) {
            // The person is away from the row that would ask: the agent
            // starts in its worktree and can finish the setup itself.
            let taken = service.inner.lock().unwrap().schedule.take_now(&id);
            if let Some(request) = taken {
                start_scheduled(&service, &id, request);
            }
        }
    });
}

/// A background session has nobody to type to it.
fn needs_prompt(request: &super::scheduled::StartRequest, images: &[String]) -> bool {
    let hook_agent = request
        .agent
        .as_deref()
        .and_then(models::Provider::from_key)
        .is_some_and(|p| p.reports_through_hooks());
    request.background && !hook_agent && request.prompt.trim().is_empty() && images.is_empty()
}

/// Starts the agent in the request's folder, in the worktree `setup` names,
/// or, for Claude Code, in the one it makes or opens by that name; with the
/// phone's pictures (#597). None once started, else why not.
fn launch_session(
    service: &Shared,
    request: super::scheduled::StartRequest,
    images: &[String],
    setup: Option<&super::scheduled::Setup>,
) -> Option<String> {
    if needs_prompt(&request, images) {
        return Some("needsPrompt".to_owned());
    }
    let super::scheduled::StartRequest {
        folder,
        config_home,
        prompt,
        background,
        agent,
        model,
        effort,
        safe_commands,
        ..
    } = request;
    // Only agents with a session allow list take one (#270).
    let safe_commands: Vec<String> = safe_commands
        .iter()
        .filter(|_| agent.as_deref().is_none_or(super::safe_commands::supports))
        .filter_map(|c| super::safe_commands::cleaned(c))
        .collect();
    {
        let model = model.as_deref().filter(|m| !m.is_empty());
        let effort = effort.as_deref().filter(|e| self::background::is_effort(e));
        let hook_agent = agent
            .as_deref()
            .and_then(models::Provider::from_key)
            .filter(|p| p.reports_through_hooks());
        let codex = agent.as_deref() == Some("codex");
        // Claude Code goes into its worktree itself, from the folder picked.
        let claude_worktree = setup.filter(|s| s.claude).map(|s| s.name.clone());
        let folder = match setup {
            Some(setup) if !setup.claude => setup.folder.clone(),
            _ => folder,
        };
        if codex {
            return start_codex(
                service,
                &folder,
                &prompt,
                images,
                background,
                model,
                effort,
                safe_commands,
            );
        }
        // Gemini CLI, Copilot CLI, OpenCode and cursor-agent run only in a
        // console, where their hooks or plugin report them.
        if let Some(provider) = hook_agent {
            // They take text only: the pictures' paths, to open themselves.
            let prompt = first_prompt_with_paths(&prompt, images);
            let started = hook_agents::command_name(provider)
                .and_then(crate::agent_usage::agent_executable)
                .is_some_and(|exe| {
                    // Vibe's server runs through the island's proxy, which answers its approvals and questions.
                    if provider == models::Provider::Vibe
                        && let Some((python, arguments)) = super::vibe_proxy::launch(
                            Path::new(&exe),
                            crate::hooks::APP_ID,
                            &prompt,
                        )
                    {
                        return self::background::agent_in_terminal(
                            &python,
                            &arguments,
                            Some(&folder),
                        );
                    }
                    let arguments = if provider == models::Provider::Grok {
                        hook_agents::grok_start_arguments(
                            &prompt,
                            model,
                            effort,
                            &super::safe_commands::claude_rules(&safe_commands),
                        )
                    } else {
                        hook_agents::start_arguments(provider, &prompt)
                    };
                    self::background::agent_in_terminal(&exe, &arguments, Some(&folder))
                });
            return (!started).then(|| "unavailable".to_owned());
        }
        let arguments = self::background::start_arguments(
            &self::background::with_pictures(&prompt, images),
            background,
            model,
            effort,
            claude_worktree.as_deref(),
            &super::safe_commands::claude_rules(&safe_commands),
        );
        let home = config_home.as_deref();
        let failure = if background {
            let output =
                self::background::claude(&arguments, home, Some(&folder), Duration::from_secs(30));
            // Claude Code asks only in a terminal whether a folder can be trusted.
            let untrusted = output
                .as_ref()
                .is_some_and(|o| !o.ok && o.error.contains("not trusted"));
            if untrusted {
                Some("notTrusted".to_owned())
            } else {
                command_failure(output)
            }
        } else if self::background::in_terminal(&arguments, home, Some(&folder)) {
            None
        } else {
            Some("unavailable".to_owned())
        };
        Service::list_background_jobs(service, true);
        failure
    }
}

/// The safe commands a folder suggests for New session (#270).
#[tauri::command]
pub async fn sessions_safe_commands(
    folder: String,
) -> Result<Vec<super::safe_commands::Entry>, ()> {
    tauri::async_runtime::spawn_blocking(move || super::safe_commands::suggested(&folder))
        .await
        .map_err(|_| ())
}

/// Whether an agent already uses a folder, for the New session page: a session
/// started there now gets a worktree of its own (#686).
#[tauri::command]
pub async fn sessions_folder_use(
    service: tauri::State<'_, Shared>,
    folder: String,
) -> Result<super::apart::FolderUse, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let seats = super::apart::seats(&service.inner.lock().unwrap().sessions);
        super::apart::folder_use(&folder, &seats)
    })
    .await
    .map_err(|_| ())
}

/// What new worktrees of a folder's repository get (#639): the files copied
/// and the setup command, with what the repository suggests. None outside one.
#[tauri::command]
pub async fn sessions_worktree_setup(
    service: tauri::State<'_, Shared>,
    folder: String,
    config_home: Option<String>,
) -> Result<Option<super::worktree_setup::Overview>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let root = finish::root_of(&folder)?;
        let sessions = sessions_folder(&service)?;
        Some(super::worktree_setup::overview(
            &sessions,
            &root,
            config_home.as_deref(),
        ))
    })
    .await
    .map_err(|_| ())
}

/// Sets both for the repository at `root`, and answers as
/// `sessions_worktree_setup` does.
#[tauri::command]
pub async fn sessions_worktree_setup_save(
    service: tauri::State<'_, Shared>,
    root: String,
    copy: Vec<String>,
    command: String,
    config_home: Option<String>,
) -> Result<Option<super::worktree_setup::Overview>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let sessions = sessions_folder(&service)?;
        super::worktree_setup::save(&sessions, &root, &copy, &command, now());
        Some(super::worktree_setup::overview(
            &sessions,
            &root,
            config_home.as_deref(),
        ))
    })
    .await
    .map_err(|_| ())
}

/// The folder of the session's worktree, when it works in one.
fn worktree_of(service: &Shared, session: &str) -> Option<String> {
    let inner = service.inner.lock().unwrap();
    let cwd = &inner.sessions.iter().find(|s| s.id == session)?.cwd;
    super::worktree::worktree_folder(cwd)
}

/// Removes the worktree the island made for a session, keeping its branch.
/// One with changes stays unless `anyway` says to lose them.
#[tauri::command]
pub async fn sessions_worktree_remove(
    service: tauri::State<'_, Shared>,
    session_id: String,
    anyway: bool,
) -> Result<super::worktree::Removal, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || match worktree_of(&service, &session_id) {
        Some(folder) => super::worktree::remove(&folder, anyway),
        None => super::worktree::Removal::Failed {
            message: String::new(),
        },
    })
    .await
    .map_err(|_| ())
}

/// The branch a session's worktree is on, for Copy branch.
#[tauri::command]
pub async fn sessions_worktree_branch(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<Option<String>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let folder = worktree_of(&service, &session_id)?;
        std::path::Path::new(&folder)
            .exists()
            .then(|| super::worktree::branch(&folder))
            .flatten()
    })
    .await
    .map_err(|_| ())
}

/// Opens the session's worktree in Explorer.
#[tauri::command]
pub async fn sessions_worktree_open(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<bool, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        worktree_of(&service, &session_id).is_some_and(|folder| open_folder(&folder))
    })
    .await
    .map_err(|_| ())
}

/// The folder a session's finished work is in and the files it changed
/// (#618); None while its agent works, and for one on another computer or in
/// a container.
fn finished_work(service: &Shared, session: &str) -> Option<(String, HashSet<u64>)> {
    let inner = service.inner.lock().unwrap();
    let session = inner.sessions.iter().find(|s| s.id == session)?;
    let done = matches!(
        session.phase,
        super::models::SessionPhase::Finished | super::models::SessionPhase::Idle
    );
    if !done || session.remote.is_some() {
        return None;
    }
    let keys = session
        .session_handoff
        .iter()
        .chain(session.handoff.iter())
        .flat_map(|h| h.changed_keys.iter().copied())
        .collect();
    Some((session.cwd.clone(), keys))
}

/// Runs `action` with this computer's `gh`, when it has one.
fn with_gh<T>(action: impl FnOnce(Option<finish::Gh>) -> T) -> T {
    match finish::gh_executable() {
        Some(gh) => action(Some(&|arguments, folder| {
            finish::run_gh(&gh, arguments, folder)
        })),
        None => action(None),
    }
}

/// Which step a session's finished work is at (#618); null when nothing is
/// left to do. `online` asks GitHub about its pull request.
#[tauri::command]
pub async fn sessions_finish_status(
    service: tauri::State<'_, Shared>,
    session_id: String,
    name: String,
    online: bool,
) -> Result<Option<finish::Status>, ()> {
    let service = service.inner().clone();
    let look = if online {
        finish::Look::Online
    } else {
        finish::Look::Here
    };
    tauri::async_runtime::spawn_blocking(move || {
        finish_status(&service, &session_id, Some(&name), look)
    })
    .await
    .map_err(|_| ())
}

/// The same for the phone; without a name, the session's own.
pub(crate) fn finish_status(
    service: &Shared,
    session: &str,
    name: Option<&str>,
    look: finish::Look,
) -> Option<finish::Status> {
    let (folder, keys) = finished_work(service, session)?;
    let name = match name {
        Some(name) => name.to_owned(),
        None => {
            let inner = service.inner.lock().unwrap();
            inner
                .sessions
                .iter()
                .find(|s| s.id == session)?
                .name
                .clone()
        }
    };
    if look == finish::Look::Fresh {
        finish::ask_again(&folder);
    }
    with_gh(|gh| finish::status(&folder, &keys, &name, look != finish::Look::Here, gh))
}

/// Everything uncommitted in the session's checkout, for See changes.
#[tauri::command]
pub async fn sessions_finish_changes(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<Option<Vec<FileDiff>>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        finish::changes(&finished_work(&service, &session_id)?.0)
    })
    .await
    .map_err(|_| ())
}

/// Commits the picked files; the new commit, or why not.
#[tauri::command]
pub async fn sessions_finish_commit(
    service: tauri::State<'_, Shared>,
    session_id: String,
    head: String,
    files: Vec<String>,
    message: String,
    branch: Option<String>,
) -> Result<String, finish::Problem> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        finish_commit(
            &service,
            &session_id,
            &head,
            &files,
            &message,
            branch.as_deref(),
        )
    })
    .await
    .map_err(|_| finish::Problem::Working)?
}

/// Notes whose work is on the branch just made for it in the folder itself:
/// the next session there gets a worktree without it (#686).
fn note_branch(service: &Shared, session: &str, folder: &str, branch: Option<&str>) {
    let agent = {
        let inner = service.inner.lock().unwrap();
        let session = inner.sessions.iter().find(|s| s.id == session);
        session.map(|s| s.provider)
    };
    if let (Some(name), Some(agent)) = (branch, agent) {
        super::worktree::note_branch(folder, name, agent);
    }
}

pub(crate) fn finish_commit(
    service: &Shared,
    session: &str,
    head: &str,
    files: &[String],
    message: &str,
    branch: Option<&str>,
) -> Result<String, finish::Problem> {
    let (folder, _) = finished_work(service, session).ok_or(finish::Problem::Working)?;
    let done = finish::commit(&folder, head, files, message, branch);
    note_branch(service, session, &folder, branch);
    done
}

/// Pushes the branch and opens its draft pull request, or the host's page
/// for one where `gh` can't.
#[tauri::command]
pub async fn sessions_finish_open_pr(
    service: tauri::State<'_, Shared>,
    session_id: String,
    head: String,
    branch: Option<String>,
) -> Result<finish::Opened, finish::Problem> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let opened = finish_open_pr(&service, &session_id, &head, branch.as_deref())?;
        if let finish::Opened::Pushed { url: Some(url) } = &opened {
            crate::programs::open_link(url);
        }
        Ok(opened)
    })
    .await
    .map_err(|_| finish::Problem::Working)?
}

/// The page of a pushed branch opens where the person is: the phone gets its address.
pub(crate) fn finish_open_pr(
    service: &Shared,
    session: &str,
    head: &str,
    branch: Option<&str>,
) -> Result<finish::Opened, finish::Problem> {
    let (folder, _) = finished_work(service, session).ok_or(finish::Problem::Working)?;
    let done = with_gh(|gh| finish::open_pr(&folder, head, branch, gh));
    note_branch(service, session, &folder, branch);
    done
}

/// The end of a failed check's log.
#[tauri::command]
pub async fn sessions_finish_log(
    service: tauri::State<'_, Shared>,
    session_id: String,
    check: String,
) -> Result<String, finish::Problem> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || finish_log(&service, &session_id, &check))
        .await
        .map_err(|_| finish::Problem::Working)?
}

pub(crate) fn finish_log(
    service: &Shared,
    session: &str,
    check: &str,
) -> Result<String, finish::Problem> {
    let (folder, _) = finished_work(service, session).ok_or(finish::Problem::Working)?;
    with_gh(|gh| finish::log(&folder, check, gh))
}

/// Removes a merged session's worktree and its local branch.
#[tauri::command]
pub async fn sessions_finish_clean_up(
    service: tauri::State<'_, Shared>,
    session_id: String,
    head: String,
    anyway: bool,
) -> Result<(), finish::Problem> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        finish_clean_up(&service, &session_id, &head, anyway)
    })
    .await
    .map_err(|_| finish::Problem::Working)?
}

/// Whether any session's agent is at work in the worktree `folder` is in.
fn worked_in(service: &Shared, folder: &str) -> bool {
    let place = |folder: &str| {
        super::worktree::worktree_folder(folder).map(|f| super::worktree::comparable(&f))
    };
    let wanted = place(folder);
    let inner = service.inner.lock().unwrap();
    inner.sessions.iter().any(|s| {
        // One in WSL on a Windows drive works in the same folder (#657).
        let cwd = match &s.windows_folder {
            Some(folder) => folder,
            None if s.remote.is_none() => &s.cwd,
            None => return false,
        };
        (s.phase.is_active() || s.phase.is_waiting()) && wanted.is_some() && place(cwd) == wanted
    })
}

pub(crate) fn finish_clean_up(
    service: &Shared,
    session: &str,
    head: &str,
    anyway: bool,
) -> Result<(), finish::Problem> {
    let (folder, _) = finished_work(service, session).ok_or(finish::Problem::Working)?;
    if worked_in(service, &folder) {
        return Err(finish::Problem::Working);
    }
    // A background session of Claude Code's goes with its worktree, as its
    // Remove does; the island's own and a terminal's lose only the folder.
    let job = !super::worktree::is_own(&folder) && service.background_of(session).is_some();
    let remove = |anyway: bool| {
        // GitHub took a moment to answer: its agent, or another one in the
        // same worktree, may be at work by now.
        if finished_work(service, session).is_none() || worked_in(service, &folder) {
            return super::worktree::Removal::Failed {
                message: String::new(),
            };
        }
        if job {
            remove_job(service, session, anyway)
        } else {
            super::worktree::remove_made(&folder, anyway)
        }
    };
    with_gh(|gh| finish::clean_up(&folder, head, anyway, gh, &remove))
}

/// Leaves a merged session's worktree, and doesn't ask again.
#[tauri::command]
pub async fn sessions_finish_keep(
    service: tauri::State<'_, Shared>,
    session_id: String,
    head: String,
) -> Result<(), finish::Problem> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || finish_keep(&service, &session_id, &head))
        .await
        .map_err(|_| finish::Problem::Working)?
}

pub(crate) fn finish_keep(
    service: &Shared,
    session: &str,
    head: &str,
) -> Result<(), finish::Problem> {
    let (folder, _) = finished_work(service, session).ok_or(finish::Problem::Working)?;
    finish::keep(&folder, head)
}

/// Opens a folder in Explorer or the desktop's file manager.
fn open_folder(folder: &str) -> bool {
    if !std::path::Path::new(folder).is_dir() {
        return false;
    }
    #[cfg(windows)]
    {
        std::process::Command::new("explorer.exe")
            .arg(folder)
            .spawn()
            .is_ok()
    }
    #[cfg(target_os = "linux")]
    {
        crate::linux::files::open_folder(folder)
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        std::process::Command::new("open")
            .arg(folder)
            .spawn()
            .is_ok()
    }
}

// MARK: Recent (#332)

/// Files Recent read, and the rows it last listed, which actions look up by key.
static RECENT_CACHE: Mutex<Option<super::recent::Cache>> = Mutex::new(None);
static RECENT_ROWS: Mutex<Vec<super::recent::Recent>> = Mutex::new(Vec::new());

/// Codex's homes: the usual one and those saved for its accounts.
fn recent_codex_homes(prefs: &Value) -> Vec<PathBuf> {
    let mut homes: Vec<PathBuf> = super::codex::client::codex_home().into_iter().collect();
    let saved = crate::agent_usage::profiles::decode(prefs.pointer("/island/agentsCodexProfiles"));
    homes.extend(saved.into_iter().map(|p| PathBuf::from(p.directory)));
    let mut seen = HashSet::new();
    homes.retain(|h| seen.insert(super::accounts::canonical(h)));
    homes
}

/// Sessions that ended in the last `days` days, newest first (#332).
#[tauri::command]
pub async fn sessions_recent(
    service: tauri::State<'_, Shared>,
    prefs: tauri::State<'_, crate::prefs::Prefs>,
    days: Option<f64>,
) -> Result<Vec<super::recent::Recent>, ()> {
    let service = service.inner().clone();
    let prefs = prefs.get();
    tauri::async_runtime::spawn_blocking(move || {
        let Some(user) = crate::hooks::installer::home_dir() else {
            return vec![];
        };
        let (previews, live) = {
            let inner = service.inner.lock().unwrap();
            let live: HashSet<String> = inner.sessions.iter().map(|s| s.id.clone()).collect();
            (inner.engine.policy().previews, live)
        };
        let claude = registry::homes(&user);
        let codex = recent_codex_homes(&prefs);
        let grok = hook_agents::installer::grok_folder(&user);
        let mut rows = {
            let mut cache = RECENT_CACHE.lock().unwrap();
            super::recent::scan(
                &claude,
                &codex,
                &grok,
                super::recent::clamp_days(days),
                previews,
                &live,
                cache.get_or_insert_with(Default::default),
                SystemTime::now(),
            )
        };
        // An account's name beside the row, only when more than one shows (#216).
        let claude_homes: HashSet<String> = rows
            .iter()
            .filter(|r| r.provider == super::recent::Agent::Claude)
            .map(|r| super::accounts::canonical(Path::new(&r.home)))
            .collect();
        if claude_homes.len() > 1 {
            let accounts = super::accounts::current(&user);
            for row in rows
                .iter_mut()
                .filter(|r| r.provider == super::recent::Agent::Claude)
            {
                row.account_label = Some(
                    super::accounts::find(&row.home, &accounts)
                        .map(|a| a.name.clone())
                        .unwrap_or_else(|| super::accounts::name_for(Path::new(&row.home), &user)),
                );
            }
        }
        *RECENT_ROWS.lock().unwrap() = rows.clone();
        rows
    })
    .await
    .map_err(|_| ())
}

fn recent_row(key: &str) -> Option<super::recent::Recent> {
    RECENT_ROWS
        .lock()
        .unwrap()
        .iter()
        .find(|r| r.key == key)
        .cloned()
}

/// The `CODEX_HOME` a Codex home needs; none for the usual one.
fn codex_variable(home: &str) -> Option<(String, String)> {
    let user = crate::hooks::installer::home_dir()?;
    (!super::recent::is_usual_codex_home(Path::new(home), &user))
        .then(|| ("CODEX_HOME".to_owned(), home.to_owned()))
}

/// Brings back a session Recent lists (#332): in the person's terminal, in
/// the background, or as a fork. `folder` is "recreate" to make its removed
/// worktree again, or "root" to go on in the repository's own folder. None
/// once started, else "folderGone", "notTrusted", "needsPrompt",
/// "codexNotStarted", "unavailable", "worktreeFailed[: what git said]" or
/// the agent's own words.
#[tauri::command]
pub async fn sessions_recent_resume(
    service: tauri::State<'_, Shared>,
    key: String,
    mode: String,
    folder: Option<String>,
    prompt: Option<String>,
) -> Result<Option<String>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let Some(mode) = super::recent::Mode::from_key(&mode) else {
            return Some("unavailable".to_owned());
        };
        resume_recent(&service, &key, mode, folder.as_deref(), prompt, &[])
    })
    .await
    .map_err(|_| ())
}

/// What `sessions_recent_resume` does, with the pictures the phone sent with
/// the prompt (#597).
pub(crate) fn resume_recent(
    service: &Shared,
    key: &str,
    mode: super::recent::Mode,
    folder: Option<&str>,
    prompt: Option<String>,
    images: &[String],
) -> Option<String> {
    use super::recent::{Agent, Mode};
    {
        let Some(row) = recent_row(key) else {
            return Some("unavailable".to_owned());
        };
        let mut place = row.cwd.clone();
        match folder {
            Some("recreate") => {
                if let Err(said) = super::worktree::recreate(&row.cwd, row.branch.as_deref()) {
                    return Some(if said.is_empty() {
                        "worktreeFailed".to_owned()
                    } else {
                        format!("worktreeFailed: {said}")
                    });
                }
                // It lost its ignored files too (#639).
                let root = super::worktree::repository_of(&row.cwd);
                if let (Some(sessions), Some(worktree)) = (
                    sessions_folder(service),
                    super::worktree::worktree_folder(&row.cwd),
                ) {
                    let set = super::worktree_setup::settings(&sessions, root);
                    let files = super::worktree_setup::to_copy(root, &set.copy);
                    super::worktree_setup::copy(root, &worktree, &files);
                }
            }
            Some("root") => place = super::worktree::repository_of(&row.cwd).to_owned(),
            _ => {}
        }
        if !Path::new(&place).is_dir() {
            return Some("folderGone".to_owned());
        }
        let failure = match (row.provider, mode) {
            (Agent::Claude, Mode::Background) => {
                let prompt =
                    self::background::with_pictures(prompt.as_deref().unwrap_or(""), images);
                let arguments = super::recent::arguments(
                    Agent::Claude,
                    &row.id,
                    Mode::Background,
                    None,
                    Some(&prompt),
                );
                let output = self::background::claude(
                    &arguments,
                    Some(&row.home),
                    Some(&place),
                    Duration::from_secs(30),
                );
                let untrusted = output
                    .as_ref()
                    .is_some_and(|o| !o.ok && o.error.contains("not trusted"));
                let failure = if untrusted {
                    Some("notTrusted".to_owned())
                } else {
                    command_failure(output)
                };
                Service::list_background_jobs(service, true);
                failure
            }
            (Agent::Codex, Mode::Background) => {
                if !row.can_background {
                    return Some("unavailable".to_owned());
                }
                let prompt = prompt.unwrap_or_default();
                if prompt.trim().is_empty() && images.is_empty() {
                    return Some("needsPrompt".to_owned());
                }
                revive_codex(service, &row.id, &prompt, images)
            }
            (Agent::Claude, mode) => {
                // A fork of a session in its own worktree gets one of its
                // own, and so does one of a folder another agent uses (#686).
                let root = super::worktree::repository_of(&row.cwd).to_owned();
                let own = super::worktree::worktree_name(&row.cwd);
                let taken = || {
                    let seats = super::apart::seats(&service.inner.lock().unwrap().sessions);
                    super::apart::folder_use(&place, &seats).agent.is_some()
                };
                let apart =
                    mode == Mode::Fork && Path::new(&root).is_dir() && (own.is_some() || taken());
                let fork_worktree = apart.then(|| {
                    let base = own.as_deref().unwrap_or("session");
                    super::worktree::exclude_worktrees(&root);
                    super::worktree::reserve_name(Some(&format!("{base}-fork")), "", &root)
                });
                if fork_worktree.is_some() && own.is_some() {
                    place = root;
                }
                let arguments = super::recent::arguments(
                    Agent::Claude,
                    &row.id,
                    mode,
                    fork_worktree.as_deref(),
                    None,
                );
                (!self::background::in_terminal(&arguments, Some(&row.home), Some(&place)))
                    .then(|| "unavailable".to_owned())
            }
            (Agent::Grok, Mode::Background) => Some("unavailable".to_owned()),
            (Agent::Grok, mode) => {
                let arguments = super::recent::arguments(Agent::Grok, &row.id, mode, None, None);
                let started =
                    crate::agent_usage::agent_executable("grok").is_some_and(|executable| {
                        self::background::agent_in_terminal(&executable, &arguments, Some(&place))
                    });
                (!started).then(|| "unavailable".to_owned())
            }
            (Agent::Codex, mode) => {
                let arguments = super::recent::arguments(Agent::Codex, &row.id, mode, None, None);
                let variables: Vec<(String, String)> =
                    codex_variable(&row.home).into_iter().collect();
                (!self::background::codex_in_terminal_with(&arguments, Some(&place), &variables))
                    .then(|| "unavailable".to_owned())
            }
        };
        if failure.is_none() && mode != Mode::Fork {
            RECENT_ROWS.lock().unwrap().retain(|r| r.key != key);
        }
        failure
    }
}

/// Starts Codex's app server when it isn't running and waits for the island to join it.
fn codex_ready(service: &Shared) -> Option<Arc<CodexClient>> {
    let client = service.codex()?;
    if !client.connected() {
        let arguments = self::background::CODEX_DAEMON_START.map(str::to_owned);
        let started = self::background::codex(&arguments, Duration::from_secs(30));
        if !started.is_some_and(|o| o.ok) {
            return None;
        }
        // The client looks for the daemon's socket every few seconds.
        let deadline = std::time::Instant::now() + Duration::from_secs(10);
        while !client.connected() && std::time::Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(200));
        }
    }
    client.connected().then_some(client)
}

/// A Codex thread the island ran, loaded back into Codex's app server with a prompt.
fn revive_codex(service: &Shared, thread: &str, prompt: &str, images: &[String]) -> Option<String> {
    let Some(client) = codex_ready(service) else {
        return Some("codexNotStarted".to_owned());
    };
    let Some(answer) = client.revive_thread(thread, prompt, images, service.request_for(prompt))
    else {
        return Some("codexNotStarted".to_owned());
    };
    match answer.recv_timeout(Duration::from_secs(30)) {
        Ok(None) => None,
        Ok(Some(words)) if !words.is_empty() => Some(words),
        _ => Some("unavailable".to_owned()),
    }
}

/// Opens the folder a session Recent lists worked in, or its repository's
/// when its worktree is gone.
#[tauri::command]
pub async fn sessions_recent_open_folder(key: String) -> Result<bool, ()> {
    tauri::async_runtime::spawn_blocking(move || {
        let Some(row) = recent_row(&key) else {
            return false;
        };
        open_folder(&row.cwd) || open_folder(super::worktree::repository_of(&row.cwd))
    })
    .await
    .map_err(|_| ())
}

/// The command that brings a session back by hand, for Copy.
#[tauri::command]
pub async fn sessions_recent_command(key: String) -> Result<Option<String>, ()> {
    tauri::async_runtime::spawn_blocking(move || {
        let row = recent_row(&key)?;
        let user = crate::hooks::installer::home_dir()?;
        let variable = match row.provider {
            super::recent::Agent::Claude => {
                self::background::config_variable(Some(&row.home), &user)
                    .map(|v| (registry::CONFIG_VARIABLE.to_owned(), v))
            }
            super::recent::Agent::Codex => codex_variable(&row.home),
            super::recent::Agent::Grok => None,
        };
        Some(super::recent::command_line(
            row.provider,
            &row.id,
            &row.cwd,
            variable.as_ref().map(|(k, v)| (k.as_str(), v.as_str())),
            cfg!(windows),
        ))
    })
    .await
    .map_err(|_| ())
}

/// Codex in a console, or as a thread its shared app-server runs with no
/// terminal, started first when it isn't running.
#[allow(clippy::too_many_arguments)]
fn start_codex(
    service: &Shared,
    folder: &str,
    prompt: &str,
    images: &[String],
    background: bool,
    model: Option<&str>,
    effort: Option<&str>,
    safe_commands: Vec<String>,
) -> Option<String> {
    if !background {
        // The console's thread is named only once it starts, in this folder.
        if !safe_commands.is_empty()
            && let Some(client) = service.codex()
        {
            client.expect_safe_commands(folder, safe_commands);
        }
        let arguments = self::background::codex_start_arguments(prompt, images, model, effort);
        return (!self::background::codex_in_terminal(&arguments, Some(folder)))
            .then(|| "unavailable".to_owned());
    }
    if prompt.trim().is_empty() && images.is_empty() {
        return Some("needsPrompt".to_owned());
    }
    service.codex()?;
    let Some(client) = codex_ready(service) else {
        return Some("codexNotStarted".to_owned());
    };
    let Some(answer) = client.start_thread(
        folder,
        model,
        effort,
        prompt.trim(),
        images,
        safe_commands,
        service.request_for(prompt),
    ) else {
        return Some("codexNotStarted".to_owned());
    };
    match answer.recv_timeout(Duration::from_secs(30)) {
        Ok(None) => None,
        Ok(Some(words)) if !words.is_empty() => Some(words),
        _ => Some("unavailable".to_owned()),
    }
}

/// Typing can take a second or two (images wait for Claude Code), so it runs off the main thread.
#[tauri::command]
pub async fn sessions_reply(
    service: tauri::State<'_, Shared>,
    session_id: String,
    text: String,
    images: Vec<String>,
) -> Result<Option<&'static str>, ()> {
    let service = service.inner().clone();
    let text = reply_text(&text);
    let images: Vec<String> = images.into_iter().take(5).collect();
    tauri::async_runtime::spawn_blocking(move || service.reply(&session_id, &text, &images))
        .await
        .map_err(|_| ())
}

/// The switch on a session the limit stopped: continue it when the limit
/// resets, or not (#511). False when it has no continue planned.
#[tauri::command]
pub fn sessions_set_auto_continue(
    service: tauri::State<'_, Shared>,
    session_id: String,
    on: bool,
) -> bool {
    let mut inner = service.inner.lock().unwrap();
    let planned = inner.resumer.set_on(&session_id, on);
    if planned {
        service.publish(&mut inner, now());
    }
    planned
}

// MARK: Later (#512)

/// Schedules New session's start for `at`, in seconds. The id, or None when
/// the time has passed or the list is full.
#[tauri::command]
pub fn sessions_schedule_start(
    service: tauri::State<'_, Shared>,
    request: super::scheduled::StartRequest,
    at: f64,
    limit_reset: bool,
) -> Option<String> {
    let t = now();
    if !at.is_finite() || at <= t {
        return None;
    }
    let mut inner = service.inner.lock().unwrap();
    let id = inner.schedule.add(request, at, limit_reset, t)?;
    service.publish(&mut inner, t);
    Some(id)
}

/// Edit: a new time and first prompt for a scheduled start.
#[tauri::command]
pub fn sessions_schedule_update(
    service: tauri::State<'_, Shared>,
    id: String,
    at: f64,
    limit_reset: bool,
    prompt: String,
) -> bool {
    let t = now();
    if !at.is_finite() || at <= t {
        return false;
    }
    let mut inner = service.inner.lock().unwrap();
    let done = inner.schedule.update(&id, at, limit_reset, &prompt);
    if done {
        service.publish(&mut inner, t);
    }
    done
}

/// Cancel, or Skip on a missed start. A setup command under way is stopped,
/// and a worktree made for the start goes with it, unless it has changes (#639).
#[tauri::command]
pub fn sessions_schedule_cancel(service: tauri::State<'_, Shared>, id: String) -> bool {
    let mut inner = service.inner.lock().unwrap();
    let setup = inner.schedule.start(&id).and_then(|s| s.setup.clone());
    let done = inner.schedule.cancel(&id);
    if done {
        if let Some(stop) = inner.setups.remove(&id) {
            // Its thread takes the worktree back once the command has ended.
            stop.store(true, Ordering::Relaxed);
        } else if let Some(setup) = setup {
            thread::spawn(move || super::worktree::take_back(&setup.worktree, &setup.base));
        }
        service.publish(&mut inner, now());
    }
    done
}

/// Try again: copies the files and runs the setup command once more for a
/// start whose setup failed (#639), as they are set now.
#[tauri::command]
pub async fn sessions_schedule_set_up_again(
    service: tauri::State<'_, Shared>,
    id: String,
) -> Result<bool, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let Some(start) = service
            .inner
            .lock()
            .unwrap()
            .schedule
            .set_up_again(&id, now())
        else {
            return false;
        };
        let (request, Some(mut setup)) = (start.request, start.setup) else {
            return false;
        };
        let root = super::worktree::repository_of(&setup.worktree).to_owned();
        let set = sessions_folder(&service)
            .map(|folder| super::worktree_setup::settings(&folder, &root))
            .unwrap_or_default();
        setup.command = set.command;
        let setup = with_files(setup, &root, &set.copy);
        let listed = service.inner.lock().unwrap().schedule.start(&id).is_some();
        if listed {
            show_setup(&service, Some(&id), request, setup);
        }
        listed
    })
    .await
    .map_err(|_| ())
}

/// Start now: what `sessions_start` answers, or "missing" for a start no longer listed.
#[tauri::command]
pub async fn sessions_schedule_start_now(
    service: tauri::State<'_, Shared>,
    id: String,
) -> Result<Option<String>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let request = {
            let mut inner = service.inner.lock().unwrap();
            let request = inner.schedule.take_now(&id);
            service.publish(&mut inner, now());
            request
        };
        let Some(request) = request else {
            return Some("missing".to_owned());
        };
        start_scheduled(&service, &id, request)
    })
    .await
    .map_err(|_| ())
}

/// Send when done: queues a prompt for the session's turn to end. The id,
/// or None for an empty prompt, a full queue or a session no longer listed.
#[tauri::command]
pub fn sessions_queue_prompt(
    service: tauri::State<'_, Shared>,
    session_id: String,
    text: String,
) -> Option<String> {
    let mut inner = service.inner.lock().unwrap();
    let session = inner
        .sessions
        .iter()
        .find(|s| s.id == session_id && s.ended.is_none())?
        .clone();
    let t = now();
    let id = inner.schedule.queue(&session, &text, t)?;
    service.publish(&mut inner, t);
    Some(id)
}

/// Edits a queued prompt that hasn't gone yet.
#[tauri::command]
pub fn sessions_queued_edit(service: tauri::State<'_, Shared>, id: String, text: String) -> bool {
    let mut inner = service.inner.lock().unwrap();
    let done = inner.schedule.edit(&id, &text);
    if done {
        service.publish(&mut inner, now());
    }
    done
}

/// Removes a queued or unsent prompt.
#[tauri::command]
pub fn sessions_queued_remove(service: tauri::State<'_, Shared>, id: String) -> bool {
    let mut inner = service.inner.lock().unwrap();
    let done = inner.schedule.remove(&id);
    if done {
        service.publish(&mut inner, now());
    }
    done
}

/// Stops the session's turn (#309). None when sent, else why not.
#[tauri::command]
pub async fn sessions_stop(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<Option<&'static str>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || service.stop(&session_id))
        .await
        .map_err(|_| ())
}

/// Ends a command the session left running, and what it started (#440).
/// None when done, else why not.
#[tauri::command]
pub async fn sessions_stop_running(
    service: tauri::State<'_, Shared>,
    session_id: String,
    task_id: String,
) -> Result<Option<&'static str>, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let why = super::running::stop(&session_id, &task_id);
        if why.is_none()
            && let Some(wake) = service.wake.lock().unwrap().clone()
        {
            let _ = wake.send(());
        }
        why
    })
    .await
    .map_err(|_| ())
}

/// Compacts the session's conversation, with optional instructions (#309).
#[tauri::command]
pub async fn sessions_compact(
    service: tauri::State<'_, Shared>,
    session_id: String,
    instructions: String,
) -> Result<Option<&'static str>, ()> {
    let service = service.inner().clone();
    let instructions: String = instructions.trim().chars().take(1000).collect();
    tauri::async_runtime::spawn_blocking(move || service.compact(&session_id, &instructions))
        .await
        .map_err(|_| ())
}

/// Whether every one of these sessions shows in front in its own terminal
/// tab or pane, so the waiting sound keeps quiet (#210). It asks the
/// terminals, which takes a moment, so it runs off the main thread.
#[tauri::command]
pub async fn sessions_terminal_shown(
    service: tauri::State<'_, Shared>,
    session_ids: Vec<String>,
) -> Result<bool, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        // A burst of many requests at once is not worth asking every terminal for.
        (1..=16).contains(&session_ids.len())
            && session_ids
                .iter()
                .all(|id| service.terminal_shown(id) == Some(true))
    })
    .await
    .map_err(|_| ())
}

/// What Open came to (#235).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum OpenResult {
    Opened,
    Missing,
    /// The session's tmux or zellij has no terminal attached; `sessions_attach` attaches it.
    Detached,
}

#[tauri::command]
pub async fn sessions_open(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<OpenResult, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || service.open(&session_id))
        .await
        .map_err(|_| ())
}

/// Shows an agent team's teammate: its own pane, or its lead (#311).
#[tauri::command]
pub async fn sessions_teammate_open(
    service: tauri::State<'_, Shared>,
    session_id: String,
    name: String,
) -> Result<OpenResult, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || service.open_teammate(&session_id, &name))
        .await
        .map_err(|_| ())
}

/// Types a reply into a teammate's own pane (#311). None when sent, else why not.
#[tauri::command]
pub async fn sessions_teammate_reply(
    service: tauri::State<'_, Shared>,
    session_id: String,
    name: String,
    text: String,
) -> Result<Option<&'static str>, ()> {
    let service = service.inner().clone();
    let text = reply_text(&text);
    tauri::async_runtime::spawn_blocking(move || service.reply_teammate(&session_id, &name, &text))
        .await
        .map_err(|_| ())
}

/// Whether the Claude app is on this PC, for its switches in Settings (#246).
#[tauri::command]
pub fn sessions_claude_desktop_installed() -> bool {
    super::claude_desktop::is_installed()
}

/// Attaches a session's detached tmux or zellij in a new terminal window.
#[tauri::command]
pub async fn sessions_attach(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<bool, ()> {
    let service = service.inner().clone();
    tauri::async_runtime::spawn_blocking(move || service.attach_detached(&session_id))
        .await
        .map_err(|_| ())
}

/// Images must belong to a visible message; never expose arbitrary filesystem paths.
#[tauri::command]
pub async fn sessions_image(
    service: tauri::State<'_, Shared>,
    session_id: String,
    source: String,
) -> Result<String, String> {
    {
        let inner = service.inner.lock().unwrap();
        if !inner.engine.policy().previews
            || !inner
                .sessions
                .iter()
                .filter(|s| s.id == session_id)
                .flat_map(|s| &s.chat)
                .any(|m| m.images.contains(&source))
        {
            return Err("Image unavailable".into());
        }
    }
    tauri::async_runtime::spawn_blocking(move || {
        use base64::{Engine as _, engine::general_purpose::STANDARD};
        const LIMIT: u64 = 20 * 1024 * 1024;
        let bytes = if source.starts_with("data:image/") {
            let (header, data) = source.split_once(',').ok_or("Invalid image")?;
            if !header.ends_with(";base64") || data.len() as u64 > LIMIT * 4 / 3 + 4 {
                return Err("Invalid image".to_string());
            }
            STANDARD.decode(data).map_err(|_| "Invalid image")?
        } else {
            let file = File::open(&source).map_err(|_| "Image unavailable")?;
            let mut bytes = Vec::new();
            file.take(LIMIT + 1)
                .read_to_end(&mut bytes)
                .map_err(|_| "Image unavailable")?;
            bytes
        };
        if bytes.len() as u64 > LIMIT {
            return Err("Image too large".into());
        }
        let (mime, _) = image_format(&bytes).ok_or("Unsupported image")?;
        Ok(format!("data:{mime};base64,{}", STANDARD.encode(bytes)))
    })
    .await
    .map_err(|_| "Image unavailable".to_string())?
}

impl Service {
    /// What a captured window can point at each session by (#659): its names
    /// and what its commands run.
    pub(crate) fn window_candidates(&self) -> Vec<crate::capture::origin::Candidate> {
        let sessions = self.inner.lock().unwrap().sessions.clone();
        let mut reaches = super::running::reaches();
        sessions
            .into_iter()
            .filter(|s| s.ended.is_none())
            .map(|s| {
                let reach = reaches.remove(&s.id).unwrap_or_default();
                let folder = s.cwd.rsplit(['/', '\\']).next().unwrap_or_default();
                let mut names = vec![s.project.clone(), folder.to_owned(), s.name.clone()];
                names.extend(s.title.clone());
                names.retain(|name| !name.trim().is_empty());
                crate::capture::origin::Candidate {
                    pid: match s.remote {
                        None => u32::try_from(s.pid).unwrap_or(0),
                        Some(_) => 0,
                    },
                    id: s.id,
                    names,
                    ports: reach.ports,
                    processes: reach.processes,
                }
            })
            .collect()
    }
}

/// The session as the island shows it, when its pictures may be shown: with
/// previews on and on this computer.
fn pictured(service: &Shared, session: &str) -> Option<Session> {
    let inner = service.inner.lock().unwrap();
    if !inner.engine.policy().previews {
        return None;
    }
    inner.sessions.iter().find(|s| s.id == session).cloned()
}

/// The pictures the agent made in the session's last turn (#659).
#[tauri::command]
pub async fn sessions_turn_pictures(
    service: tauri::State<'_, Shared>,
    session_id: String,
) -> Result<Vec<super::pictures::Listed>, ()> {
    let Some(session) = pictured(service.inner(), &session_id) else {
        return Ok(Vec::new());
    };
    tauri::async_runtime::spawn_blocking(move || super::pictures::list(&session))
        .await
        .map_err(|_| ())
}

/// One of them, read as it is shown; None when it can't be any more.
#[tauri::command]
pub async fn sessions_turn_picture(
    service: tauri::State<'_, Shared>,
    session_id: String,
    path: String,
) -> Result<Option<super::pictures::Shown>, ()> {
    if pictured(service.inner(), &session_id).is_none() {
        return Ok(None);
    }
    tauri::async_runtime::spawn_blocking(move || super::pictures::read(&session_id, &path))
        .await
        .map_err(|_| ())
}

/// Opens one of them in its app, copies it (`png`, as the page drew it), or
/// shows it in its folder; whether it could be.
#[tauri::command]
pub async fn sessions_turn_picture_act(
    service: tauri::State<'_, Shared>,
    session_id: String,
    path: String,
    action: String,
    png: Option<String>,
) -> Result<bool, ()> {
    if pictured(service.inner(), &session_id).is_none()
        || !super::pictures::holds(&session_id, &path)
    {
        return Ok(false);
    }
    tauri::async_runtime::spawn_blocking(move || {
        super::pictures::act(&path, &action, png.as_deref())
    })
    .await
    .map_err(|_| ())
}

/// Words for an agent that takes no pictures, with the pictures' paths after
/// them, from the island and the phone alike (#655). Never a path first: a
/// message that starts with `/` is a command to Gemini CLI. A command keeps
/// its paths on its own line, as what it is given.
fn with_picture_paths(text: &str, images: &[String]) -> String {
    if images.is_empty() {
        return text.to_owned();
    }
    if text.starts_with('/') {
        return first_prompt_with_paths(text, images);
    }
    format!(
        "{}\n\n{}",
        words_for_pictures(text, images.len()),
        images.join("\n")
    )
}

/// What a message with pictures says: its own words, or some for it.
fn words_for_pictures(text: &str, pictures: usize) -> &str {
    match (text.trim(), pictures) {
        ("", 1) => "Look at this picture:",
        ("", 2..) => "Look at these pictures:",
        (words, _) => words,
    }
}

/// The same for the prompt an agent starts with, but with spaces: with a line
/// break in an argument, Rust refuses to start the `.cmd` npm installs on Windows.
/// Never a path first: Gemini CLI takes a prompt that starts with `/` for a command.
fn first_prompt_with_paths(prompt: &str, images: &[String]) -> String {
    std::iter::once(words_for_pictures(prompt, images.len()))
        .chain(images.iter().map(String::as_str))
        .filter(|part| !part.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

pub(super) fn image_format(bytes: &[u8]) -> Option<(&'static str, &'static str)> {
    if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        Some(("image/png", "png"))
    } else if bytes.starts_with(b"\xff\xd8\xff") {
        Some(("image/jpeg", "jpg"))
    } else if bytes.starts_with(b"GIF87a") || bytes.starts_with(b"GIF89a") {
        Some(("image/gif", "gif"))
    } else if bytes.starts_with(b"RIFF") && bytes.get(8..12) == Some(b"WEBP") {
        Some(("image/webp", "webp"))
    } else if bytes.starts_with(b"BM") {
        Some(("image/bmp", "bmp"))
    } else {
        None
    }
}

/// Model and mode switches from the phone, one at a time (#497).
static SWITCHES: std::sync::Mutex<()> = std::sync::Mutex::new(());

/// What /compact says for a Codex thread the island runs (#497): why not, or
/// None once Codex began. `now` is the session as the island last looked (at
/// work, waiting on the person), None once it's gone; a thread gone from
/// Codex, or no word from it in time, can't be compacted either.
fn codex_compact(
    now: Option<(bool, bool)>,
    ask: impl FnOnce() -> Option<std::sync::mpsc::Receiver<Option<String>>>,
    patience: std::time::Duration,
) -> Option<&'static str> {
    let Some((working, waiting)) = now else {
        return Some("unreachable");
    };
    if working {
        return Some("working");
    }
    if waiting {
        return Some("waiting");
    }
    let Some(asked) = ask() else {
        return Some("unreachable");
    };
    match asked.recv_timeout(patience) {
        Ok(None) => None,
        _ => Some("unreachable"),
    }
}

/// A host's kind as the island names it (`windowsTerminal`, `tmux`, …):
/// never its process, pane, socket or device.
fn host_route(host: &hosts::Host) -> String {
    serde_json::to_value(host)
        .ok()
        .and_then(|v| v.get("kind").and_then(Value::as_str).map(str::to_string))
        .unwrap_or_else(|| "none".into())
}

/// The diagnostics line for a reply: its route and outcome, never its words.
fn reply_log_line(route: &str, refusal: Option<&str>) -> String {
    format!("reply via {route}: {}", refusal.unwrap_or("sent"))
}

/// Why a reply's Return mustn't go now, Ok when it may (#497): a request the
/// hooks hold for the session, its registry saying it waits (a dialog that
/// opened while the words went in, which would take the Return for its first
/// choice, a Yes), or another session in its terminal. No registry record
/// says nothing, as the look before typing takes it.
fn return_refusal(
    asking: bool,
    record: Option<(&str, bool)>,
    session: &str,
) -> Result<(), hosts::DeliveryError> {
    match record {
        Some((id, _)) if id != session => Err(hosts::DeliveryError::Unreachable),
        Some((_, true)) => Err(hosts::DeliveryError::Asked),
        _ if asking => Err(hosts::DeliveryError::Asked),
        _ => Ok(()),
    }
}
#[cfg(test)]
mod return_tests {
    use super::*;

    #[test]
    fn the_return_goes_only_when_nothing_started_asking() {
        assert_eq!(return_refusal(false, Some(("s1", false)), "s1"), Ok(()));
        assert_eq!(
            return_refusal(false, None, "s1"),
            Ok(()),
            "no record: as the look before typing"
        );
        // A dialog opened while the words went in: its first choice is a Yes.
        assert_eq!(
            return_refusal(false, Some(("s1", true)), "s1"),
            Err(hosts::DeliveryError::Asked)
        );
        // The hooks hold a request before the registry says so.
        assert_eq!(
            return_refusal(true, Some(("s1", false)), "s1"),
            Err(hosts::DeliveryError::Asked)
        );
        assert_eq!(
            return_refusal(true, None, "s1"),
            Err(hosts::DeliveryError::Asked)
        );
        // Another session took the terminal: not called a question.
        assert_eq!(
            return_refusal(false, Some(("s2", true)), "s1"),
            Err(hosts::DeliveryError::Unreachable)
        );
        assert_eq!(hosts::DeliveryError::Asked.code(), "asked");
    }

    #[test]
    fn a_reply_log_line_says_route_and_outcome_only() {
        let tmux = hosts::Host::Tmux {
            socket: "/tmp/tmux-1000/default".into(),
            pane: "%7".into(),
        };
        assert_eq!(host_route(&tmux), "tmux");
        assert_eq!(
            host_route(&hosts::Host::WindowsTerminal { terminal_pid: 4242 }),
            "windowsTerminal"
        );
        assert_eq!(host_route(&hosts::Host::Unknown), "unknown");
        assert_eq!(reply_log_line("tmux", None), "reply via tmux: sent");
        assert_eq!(
            reply_log_line("remote", Some("waiting")),
            "reply via remote: waiting"
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sessions::codex::state::State as CodexState;
    use crate::sessions::models::SessionPhase;
    use serde_json::json;

    #[test]
    fn a_page_wakes_the_snapshots_only_when_what_it_shows_changes() {
        let mut pages = HashMap::new();
        assert!(note_page(&mut pages, "island", Some("a")), "opened");
        assert!(
            !note_page(&mut pages, "island", Some("a")),
            "the same again"
        );
        assert!(note_page(&mut pages, "island", Some("b")), "another one");
        assert!(note_page(&mut pages, "panel", Some("b")));
        assert!(note_page(&mut pages, "island", None), "back to the list");
        assert!(!note_page(&mut pages, "island", None));
        assert!(
            !note_page(&mut pages, "settings", None),
            "a page never noted"
        );
        assert_eq!(pages, HashMap::from([("panel".into(), "b".into())]));
    }

    #[test]
    fn a_closed_page_stops_showing_its_session() {
        let mut pages = HashMap::from([
            ("island".to_string(), "a".to_string()),
            ("panel".to_string(), "b".to_string()),
        ]);
        let both = shown_by(&mut pages, |_| true);
        assert_eq!(both, HashSet::from(["a".to_string(), "b".to_string()]));
        let left = shown_by(&mut pages, |page| page == "island");
        assert_eq!(left, HashSet::from(["a".to_string()]));
        assert!(!pages.contains_key("panel"), "the closed page is forgotten");
    }

    #[test]
    fn only_an_open_session_sends_its_conversation() {
        use crate::sessions::models::{ChatRole, tests::session};
        let message = |id: i64| ChatMessage {
            id,
            role: ChatRole::Assistant,
            text: format!("answer {id}"),
            images: Vec::new(),
            at: 1.0,
            ends_turn: true,
        };
        let mut sessions = vec![
            session("open", SessionPhase::Idle, 1.0, "a"),
            session("listed", SessionPhase::Idle, 1.0, "b"),
            session("quiet", SessionPhase::Idle, 1.0, "c"),
        ];
        sessions[0].chat = vec![message(1), message(2)];
        sessions[1].chat = vec![message(3)];
        let shown = HashSet::from(["open".to_string(), "gone".to_string()]);

        let held = hold_chats(&mut sessions, &shown);
        let sent = serde_json::to_value(&sessions).unwrap();
        assert_eq!(
            sent[0]["chat"].as_array().unwrap().len(),
            2,
            "the open one keeps it"
        );
        assert_eq!(sent[1]["chat"], json!([]), "a listed one goes without");
        assert_eq!(sent[2]["chat"], json!([]));

        restore_chats(&mut sessions, held);
        assert_eq!(sessions[0].chat, vec![message(1), message(2)]);
        assert_eq!(sessions[1].chat, vec![message(3)], "and has it back after");
        assert!(sessions[2].chat.is_empty());
    }

    #[test]
    fn shift_tab_only_where_the_screen_is_read_after_it() {
        use hosts::Host;
        let hosts = [Host::Conhost, Host::Alacritty { window: 1 }, Host::Unknown];
        for host in &hosts {
            assert_eq!(
                mode_cycles(host),
                hosts::takes_keys(host) && crate::sessions::aider::reads_screen(host),
                "{host:?}"
            );
        }
        assert!(!mode_cycles(&Host::Unknown));
    }

    #[test]
    fn a_codex_compact_says_began_only_once_codex_did() {
        use std::sync::mpsc::channel;
        let quick = std::time::Duration::from_millis(50);
        let answered = |answer: Option<Option<String>>| {
            move || {
                let (tx, rx) = channel();
                if let Some(answer) = answer {
                    tx.send(answer).unwrap();
                }
                // A sender dropped without a word: no answer in time.
                Some(rx)
            }
        };
        assert_eq!(
            codex_compact(Some((false, false)), answered(Some(None)), quick),
            None
        );
        assert_eq!(
            codex_compact(None, answered(Some(None)), quick),
            Some("unreachable"),
            "a session that ended meanwhile"
        );
        assert_eq!(
            codex_compact(Some((false, false)), || None, quick),
            Some("unreachable"),
            "a thread gone from Codex"
        );
        assert_eq!(
            codex_compact(
                Some((false, false)),
                answered(Some(Some("no".into()))),
                quick
            ),
            Some("unreachable"),
            "Codex said no"
        );
        assert_eq!(
            codex_compact(Some((false, false)), answered(None), quick),
            Some("unreachable"),
            "no word in time"
        );
        assert_eq!(
            codex_compact(Some((true, false)), || None, quick),
            Some("working")
        );
        assert_eq!(
            codex_compact(Some((false, true)), || None, quick),
            Some("waiting")
        );
    }

    #[test]
    fn a_prompt_put_back_by_a_stop_is_cleared_row_by_row() {
        assert_eq!(
            clear_restored("Run the tests"),
            3,
            "a short prompt: its row and two to spare"
        );
        assert_eq!(
            clear_restored("Run the whole suite\nthen the linter\nand the build"),
            7,
            "a row a line, and a press for each line break"
        );
        assert_eq!(
            clear_restored("fix a\nfix b\nfix c\nfix d"),
            9,
            "four lines: four rows, three breaks, two to spare"
        );
        assert_eq!(
            clear_restored(&"a".repeat(41)),
            5,
            "a long line counts its rows 20 wide"
        );
        assert_eq!(
            clear_restored("one\n\ntwo"),
            7,
            "an empty line is a row too"
        );
        assert_eq!(clear_restored(""), 40, "words not read: 40 rows");
        assert_eq!(
            clear_restored(&"word ".repeat(2000)),
            400,
            "never more than 400 presses"
        );
    }

    #[test]
    fn a_stop_clears_only_once_the_session_rests_and_took_the_prompt_back() {
        use models::RegistryStatus::{Busy, Idle, Shell, Waiting};
        assert_eq!(rest_of(true, true, Some(Idle)), Some(true), "at rest");
        assert_eq!(
            rest_of(true, true, Some(Shell)),
            Some(true),
            "at rest, a shell running"
        );
        assert_eq!(rest_of(true, true, Some(Busy)), None, "still busy: wait");
        assert_eq!(rest_of(false, false, None), None, "a record not read: wait");
        assert_eq!(
            rest_of(true, true, Some(Waiting)),
            Some(false),
            "never into a dialog"
        );
        assert_eq!(
            rest_of(true, false, Some(Idle)),
            Some(false),
            "another session in its place"
        );
        assert_eq!(rest_of(true, true, None), Some(false), "a status not known");
        assert!(interrupted(
            r#"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#
        ));
        assert!(!interrupted(r#"{"type":"last-prompt"}"#));
        let dir = std::env::temp_dir().join(format!("ob-written-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("t.jsonl");
        std::fs::write(&path, "before\n").unwrap();
        let len = std::fs::metadata(&path).unwrap().len();
        std::fs::write(&path, "before\nafter\n").unwrap();
        assert_eq!(
            written_since(Some(&path), Some(len)),
            "after\n",
            "only what came after"
        );
        assert_eq!(
            written_since(Some(&path), Some(999)),
            "",
            "past its end: nothing"
        );
        assert_eq!(
            written_since(Some(&path), None),
            "",
            "its length before not known: nothing"
        );
        assert_eq!(written_since(None, Some(0)), "");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn an_agent_that_takes_only_words_gets_the_pictures_paths() {
        let images = ["/tmp/a.jpg".to_owned(), "/tmp/b.png".to_owned()];
        // The Mac's tests read the same texts (AgentCLI.reply).
        let all: Value = serde_json::from_str(include_str!("../phone/phone_cases.json")).unwrap();
        let cases = all["withPictures"].as_array().unwrap();
        assert!(!cases.is_empty());
        for case in cases {
            let pictures: Vec<String> = serde_json::from_value(case["pictures"].clone()).unwrap();
            let sent = with_picture_paths(case["text"].as_str().unwrap(), &pictures);
            assert_eq!(sent, case["expect"].as_str().unwrap());
            assert!(pictures.iter().all(|p| sent.contains(p.as_str())));
            assert!(!pictures.iter().any(|p| sent.starts_with(p.as_str())));
        }
        assert_eq!(
            first_prompt_with_paths(" look ", &images),
            images
                .iter()
                .fold("look".to_owned(), |line, path| format!("{line} {path}"))
        );
        assert_eq!(
            first_prompt_with_paths("", &images[..1]),
            "Look at this picture: /tmp/a.jpg"
        );
        assert!(first_prompt_with_paths(" ", &images).starts_with("Look at these pictures: /"));
        assert_eq!(first_prompt_with_paths("", &[]), "");
        assert_eq!(first_prompt_with_paths("look", &[]), "look");
    }

    #[test]
    fn a_refused_codex_reply_says_whether_it_waits() {
        let mut codex = CodexState::default();
        for id in ["idle", "asks", "terminal"] {
            codex.upsert_thread(
                &json!({"id": id, "cwd": "C:\\code\\app", "status": {"type": "idle"}}),
            );
        }
        codex.request(
            json!(1),
            "item/commandExecution/requestApproval",
            &json!({"threadId": "asks", "command": "ls"}),
            1.0,
        );
        codex.request(
            json!(2),
            "mcpServer/elicitation/request",
            &json!({"threadId": "terminal"}),
            1.0,
        );
        let (sessions, _) = codex.snapshot(1.0, ContentPolicy::default());
        assert_eq!(codex_refusal(&sessions, "asks"), "waiting");
        assert_eq!(codex_refusal(&sessions, "terminal"), "waiting");
        assert_eq!(
            codex_refusal(&sessions, "idle"),
            "unreachable",
            "an idle session refused means Codex could not be reached"
        );
        assert_eq!(codex_refusal(&sessions, "gone"), "unreachable");
        assert_eq!(codex_refusal(&[], "idle"), "unreachable");
    }

    /// Grok asks with keys, so Always proceed answers it from the snapshot
    /// (#602): after the rules, and never a question.
    #[test]
    fn always_proceed_answers_grok_after_the_rules_and_no_question() {
        use crate::sessions::auto_mode::{Reason, settings_from_prefs};
        use crate::sessions::rules::{Action, Outcome, Rule, Target};
        let ruling = |action| {
            Some(Outcome {
                action,
                rule: Rule {
                    id: "r".into(),
                    action,
                    target: Target::Command,
                    pattern: "x".into(),
                    outside: false,
                    folder: None,
                    agents: Vec::new(),
                    on: true,
                },
            })
        };
        let on = settings_from_prefs(&serde_json::json!({"sessions": {
            "alwaysProceedGrok": true, "alwaysProceedClaude": true,
        }}));
        let off = settings_from_prefs(&serde_json::json!({}));
        let mut session = crate::sessions::sample::waiting(1, "/w/app", 1.0);
        session.provider = models::Provider::Grok;
        let mut ask = session.permission.clone().unwrap();
        ask.questions.clear();
        let proceeds = |answer: Option<OwnAnswer>, why| matches!(answer, Some(OwnAnswer::Proceed(reason)) if reason == why);
        assert!(proceeds(
            OwnAnswer::of(&session, &ask, None, &on),
            Reason::AlwaysProceed
        ));
        assert!(OwnAnswer::of(&session, &ask, None, &off).is_none());
        assert!(OwnAnswer::of(&session, &ask, ruling(Action::Ask), &on).is_none());
        for action in [Action::Allow, Action::Deny] {
            assert!(matches!(
                OwnAnswer::of(&session, &ask, ruling(action), &on),
                Some(OwnAnswer::Rule(outcome)) if outcome.action == action
            ));
        }
        session.auto_mode = true;
        assert!(proceeds(
            OwnAnswer::of(&session, &ask, None, &off),
            Reason::AutoMode
        ));
        let mut question = ask.clone();
        question.questions = vec![models::Question {
            question: "Which?".into(),
            ..Default::default()
        }];
        assert!(OwnAnswer::of(&session, &question, None, &on).is_none());
        // Claude Code's hook was answered as it came.
        session.provider = models::Provider::Claude;
        assert!(OwnAnswer::of(&session, &ask, None, &on).is_none());
    }

    #[test]
    fn a_ruled_ask_leaves_the_snapshot_and_comes_back_if_its_answer_didnt_go() {
        use crate::sessions::rules::{Action, Outcome, Rule, Target};
        let rule = |action| Outcome {
            action,
            rule: Rule {
                id: "r".into(),
                action,
                target: Target::Command,
                pattern: "x".into(),
                outside: false,
                folder: None,
                agents: Vec::new(),
                on: true,
            },
        };
        let mut session = crate::sessions::sample::waiting(1, "/w/app", 1.0);
        session.phase = SessionPhase::WaitingPermission;
        let first = session.permission.clone().unwrap();
        let mut second = first.clone();
        second.request_id = "second".into();
        session.later_asks = vec![second];
        let mut sessions = vec![session];
        let id = sessions[0].id.clone();
        let mut events = vec![SessionEvent::NeedsPermission {
            id: id.clone(),
            tool: "Bash".into(),
        }];
        let mut ruled = HashMap::new();
        let mut queue = Vec::new();
        // The first is denied by a rule, the second asks.
        let decide = |session: &Session, ask: &models::Permission| {
            let ruling = rule(if ask.request_id == "second" {
                Action::Ask
            } else {
                Action::Deny
            });
            OwnAnswer::of(
                session,
                ask,
                Some(ruling),
                &crate::sessions::auto_mode::Settings::none(),
            )
        };
        rule_asks(
            &mut ruled,
            &mut queue,
            &mut sessions,
            &mut events,
            2.0,
            decide,
        );
        assert_eq!(queue.len(), 1);
        assert_eq!(queue[0].1.request_id, first.request_id);
        assert_eq!(
            sessions[0].permission.as_ref().unwrap().request_id,
            "second",
            "the ask a rule keeps moves up"
        );
        assert!(sessions[0].later_asks.is_empty());
        assert_eq!(events.len(), 1, "a session still waiting keeps its event");

        // Published again: the ruled ask stays out and isn't queued twice.
        let mut again = vec![{
            let mut s = sessions[0].clone();
            s.permission = Some(first.clone());
            s.later_asks = Vec::new();
            s
        }];
        queue.clear();
        rule_asks(&mut ruled, &mut queue, &mut again, &mut events, 3.0, decide);
        assert!(queue.is_empty());
        assert!(again[0].permission.is_none());
        assert_eq!(again[0].phase, SessionPhase::RunningTool);
        assert!(events.is_empty(), "nothing rings for it");

        // Its answer didn't go: the card shows again.
        ruled.get_mut(&first.request_id).unwrap().failed = true;
        let mut shown = vec![{
            let mut s = sessions[0].clone();
            s.permission = Some(first.clone());
            s.later_asks = Vec::new();
            s
        }];
        rule_asks(&mut ruled, &mut queue, &mut shown, &mut events, 4.0, decide);
        assert!(shown[0].permission.is_some());

        // Forgotten a while after it is gone.
        rule_asks(&mut ruled, &mut queue, &mut [], &mut events, 100.0, decide);
        assert!(ruled.is_empty());
    }

    fn claude(phase: SessionPhase) -> Session {
        let mut session = crate::sessions::sample::waiting(1, "/home/me", 1.0);
        session.pid = 4242;
        session.phase = phase;
        session.permission = None;
        session.accepts_replies = true;
        session
    }

    #[test]
    fn stop_goes_only_to_a_working_claude_turn_the_island_can_press_keys_in() {
        for phase in [SessionPhase::Generating, SessionPhase::RunningTool] {
            assert_eq!(stop_refusal(&claude(phase), false, true), None, "{phase:?}");
        }
        assert_eq!(
            stop_refusal(&claude(SessionPhase::Generating), false, false),
            Some("unreachable"),
            "a terminal that takes no keys: no button"
        );
        for phase in [SessionPhase::WaitingPermission, SessionPhase::WaitingInput] {
            assert_eq!(
                stop_refusal(&claude(phase), false, true),
                Some("waiting"),
                "Escape would answer the dialog, which is Deny's job"
            );
        }
        assert_eq!(
            stop_refusal(&claude(SessionPhase::RunningTool), true, true),
            Some("waiting"),
            "a held ask the snapshot has not caught up with yet"
        );
        for phase in [
            SessionPhase::Idle,
            SessionPhase::Finished,
            SessionPhase::Limited,
        ] {
            assert_eq!(stop_refusal(&claude(phase), false, true), Some("idle"));
        }
        let mut codex = claude(SessionPhase::Generating);
        codex.provider = models::Provider::Codex;
        assert_eq!(stop_refusal(&codex, false, true), Some("unreachable"));
        let mut remote = claude(SessionPhase::Generating);
        remote.remote = Some("box".into());
        assert_eq!(stop_refusal(&remote, false, true), Some("unreachable"));
        let mut gone = claude(SessionPhase::Generating);
        gone.pid = 0;
        assert_eq!(stop_refusal(&gone, false, true), Some("unreachable"));
    }

    #[test]
    fn compact_goes_only_to_a_claude_session_that_is_not_working() {
        for phase in [SessionPhase::Idle, SessionPhase::Finished] {
            assert_eq!(compact_refusal(&claude(phase), false), None, "{phase:?}");
        }
        assert_eq!(
            compact_refusal(&claude(SessionPhase::Generating), false),
            Some("working")
        );
        assert_eq!(
            compact_refusal(&claude(SessionPhase::Background), false),
            Some("working"),
            "work goes on behind the turn"
        );
        assert_eq!(
            compact_refusal(&claude(SessionPhase::WaitingInput), false),
            Some("unreachable"),
            "a session that waits takes no typed reply"
        );
        assert_eq!(
            compact_refusal(&claude(SessionPhase::Idle), true),
            Some("waiting")
        );
        let mut deaf = claude(SessionPhase::Idle);
        deaf.accepts_replies = false;
        assert_eq!(compact_refusal(&deaf, false), Some("unreachable"));
        let mut codex = claude(SessionPhase::Idle);
        codex.provider = models::Provider::Codex;
        assert_eq!(compact_refusal(&codex, false), Some("unreachable"));
    }

    /// The phone hears that a session waits on the person (#497), where the
    /// island only greys Compact.
    #[test]
    fn the_phone_hears_a_session_waits_on_the_person() {
        let waiting = claude(SessionPhase::WaitingPermission);
        assert_eq!(compact_refusal(&waiting, false), Some("unreachable"));
        assert_eq!(phone_refusal(&waiting, false), Some("waiting"));
        assert_eq!(
            phone_refusal(&claude(SessionPhase::Idle), true),
            Some("waiting")
        );
        assert_eq!(phone_refusal(&claude(SessionPhase::Idle), false), None);
        assert_eq!(
            phone_refusal(&claude(SessionPhase::Generating), false),
            Some("working")
        );
        let mut deaf = claude(SessionPhase::Idle);
        deaf.accepts_replies = false;
        assert_eq!(phone_refusal(&deaf, false), Some("unreachable"));
        let mut codex = claude(SessionPhase::WaitingPermission);
        codex.provider = models::Provider::Codex;
        assert_eq!(phone_refusal(&codex, false), Some("unreachable"));
    }
}

#[cfg(test)]
mod auto_mode_tests {
    use super::*;
    use hook_agents::{AgentEvent, Kind};
    use models::{Permission, Provider, Question};

    fn event(kind: Kind) -> AgentEvent {
        AgentEvent {
            provider: Provider::Opencode,
            session_id: "s1".into(),
            pid: 1,
            cwd: None,
            date: 1.0,
            kind,
        }
    }

    /// Always proceed answers a tool's request, never a question (#234).
    #[test]
    fn only_a_tools_request_is_allowable() {
        let asked = Permission::new("per_1", "Bash", Some("rm -rf build"), false, 1.0);
        let events = vec![
            event(Kind::Question),
            event(Kind::Permission(asked.clone())),
        ];
        assert_eq!(allowable(&events, "per_1"), Some(asked.clone()));
        assert_eq!(allowable(&events, "per_2"), None, "another request");
        let mut question = Permission::new("q_1", "AskUserQuestion", None, false, 1.0);
        question.questions = vec![Question {
            question: "Which?".into(),
            header: None,
            options: Vec::new(),
            multi_select: false,
        }];
        let held = vec![event(Kind::HeldPermission(question))];
        assert_eq!(
            allowable(&held, "q_1"),
            None,
            "a question waits on the person"
        );
        let vibe = vec![event(Kind::HeldPermission(asked))];
        assert!(
            allowable(&vibe, "per_1").is_some(),
            "Vibe's approvals held by its proxy"
        );
    }
}

/// Whether a person sits at a Claude Code session, so its prompts may ask for
/// a last line (#658): never `claude -p`, nor a job in the background. The
/// first prompt can come before its record was read, which is read then.
fn claude_attended(inner: &Inner, session: &str) -> bool {
    let sits = |record: &models::SessionRecord| {
        record.job.is_none() && super::sentence::attended(record.entrypoint.as_deref())
    };
    if let Some(record) = inner.engine.record(session) {
        return sits(record);
    }
    hooks::installer::home_dir().is_some_and(|home| {
        registry::scan(&registry_files(&home), pid_domains(), process_start)
            .records
            .iter()
            .find(|r| r.session_id == session)
            .is_some_and(sits)
    })
}

/// The session an event is about.
fn event_id(event: &models::SessionEvent) -> &str {
    match event {
        models::SessionEvent::NeedsPermission { id, .. }
        | models::SessionEvent::NeedsInput { id }
        | models::SessionEvent::Finished { id, .. } => id,
    }
}
