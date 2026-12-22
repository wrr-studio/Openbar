// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! The AI Agents section's usage service (AgentUsageService.swift; spec 03).
//! One background thread reads Claude Code, Codex, OpenCode and GitHub
//! Copilot logs incrementally, asks Grok's CLI for what its sessions used,
//! asks the vendor CLIs for plan limits, and
//! emits `agents://snapshot` on change and `agents://event` for notices.
//! Everything is local; the only network use of its own is the daily price
//! list and, once the person adds a key for it, their xAI API team (#602).

mod archive;
mod claude;
mod claude_app;
pub(crate) mod cli;
pub(crate) use cli::search_path;
/// Where `codex` is, for New session too.
pub(crate) use codex::executable as codex_executable;
pub(crate) use pricing::display_name as model_display_name;

/// Where a hook agent's command (`gemini`, `copilot`, `opencode`,
/// `cursor-agent`) is, for New session: the PATH, then where npm-style
/// installers and the agents' own put it.
pub(crate) fn agent_executable(name: &str) -> Option<std::path::PathBuf> {
    // Other tools install a `grok` too (the npm @vibe-kit/grok-cli), which
    // knows neither `grok usage` nor Grok's hooks: xAI's own comes first.
    if name == "grok"
        && let Some(own) = files::home()
            .map(|h| grok::own_executable(&h))
            .filter(|p| p.is_file())
    {
        return Some(own);
    }
    let exts = cli::extensions();
    let mut candidates = cli::in_dirs(&cli::search_path(), name, &exts);
    candidates.extend(cli::in_dirs(&cli::tool_dirs(), name, &exts));
    if let Some(home) = files::home() {
        let dirs = [
            home.join(".local").join("bin"),
            home.join(".opencode").join("bin"),
            home.join(".grok").join("bin"),
            // Kimi Code's install script puts its command here.
            home.join(".kimi-code").join("bin"),
            // Amp's install script puts its command here (#312).
            home.join(".amp").join("bin"),
            // MiMo Code's install scripts put its command here (#322).
            home.join(".mimocode").join("bin"),
            // Kilo Code's install script puts its command here (#315).
            home.join(".kilo").join("bin"),
            // ZCode's installer puts its command in ~/.local/bin; its runtime lives here.
            home.join(".zcode").join("runtime").join("bin"),
            // MiniMax Code CLI's installer keeps its launcher here (#320).
            home.join(".minimax-code").join("bin"),
            // Qoder's installer for Windows puts `qodercli` here; on Mac and Linux in ~/.local/bin (#318).
            home.join(".qoder").join("bin"),
        ];
        candidates.extend(cli::in_dirs(&dirs, name, &exts));
    }
    // Kiro CLI's installer for Windows puts its command in its own folder,
    // which a session started before it can't find on its PATH (#238). So
    // does TRAE CLI's, `traecli.cmd`; on Mac and Linux it is in ~/.local/bin (#317).
    if cfg!(windows)
        && let Some(local) = std::env::var_os("LOCALAPPDATA")
    {
        let local = std::path::PathBuf::from(local);
        let dirs = [
            local.join("Kiro-Cli"),
            local.join("Programs").join("TraeCLI").join("bin"),
        ];
        candidates.extend(cli::in_dirs(&dirs, name, &exts));
    }
    cli::first_file(candidates, &[])
}
mod codex;
mod files;
mod grok;
mod grok_plan;
mod model;
// The database and network reads are Windows-only; their pure parts are tested everywhere.
#[cfg_attr(not(windows), allow(dead_code))]
mod opencode;
mod parse;
#[cfg_attr(not(windows), allow(dead_code))]
mod prices;
mod pricing;
pub(crate) mod profiles;
mod store;
mod summary;
mod xai_team;

use files::{Cursor, Root};
use model::{Event, LimitWindow, Limits, Plan, Provider, Time};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, SystemTime};
use store::Store;
use tauri::{AppHandle, Emitter, Manager, Runtime};

/// History covers 91 days (13 weeks).
const HORIZON: f64 = summary::DAY_COUNT as f64 * 86_400.0;
/// Logs written this recently, or holding a turn, are polled every 2 s:
/// NTFS reports an open file's appends late (§1.2).
const OPEN_LOG: f64 = 30.0 * 60.0;
const FAST: f64 = 2.0;
const TICK: f64 = 30.0;
const DISCOVERY: f64 = 10.0;
const SAVE: f64 = 5.0 * 60.0;
const DAY: f64 = 86_400.0;

/// What the commands share with the reading thread.
#[derive(Default)]
pub struct Shared {
    snapshot: Mutex<Value>,
    control: Mutex<Control>,
    wake: Condvar,
    /// The turns `follow_grok_turns` last handed over.
    grok_turns: Mutex<Vec<GrokTurn>>,
    /// When Grok's plan was last read and, when spent, its reset (`grok_plan`).
    grok_plan: Mutex<Option<(Time, Option<Time>)>>,
}

#[derive(Default)]
struct Control {
    page_visible: bool,
    /// Some(force) when the Resets card asked for a check.
    resets: Option<bool>,
    redeem: Option<Sender<String>>,
    /// Codex homes a card or Settings asked to check: one, or None for all.
    accounts: Vec<Option<String>>,
    /// Other Claude accounts a card asked to check, by id (#216).
    claude_accounts: Vec<String>,
    /// Settings asked to check Grok's plan and the xAI team now (#602).
    grok: bool,
    /// Sessions asked for the plan alone: a turn ended on a rate limit.
    grok_plan: bool,
    team: Option<TeamChange>,
    /// Grok's turns as Sessions last told them.
    grok_turns: Option<Vec<GrokTurn>>,
}

/// A Grok CLI turn, as its hooks tell Sessions.
#[derive(Clone, Debug, PartialEq)]
struct GrokTurn {
    session: String,
    project: String,
    model: String,
    started: Time,
    /// None while Grok works or waits.
    ended: Option<Time>,
    completed: bool,
}

/// What Settings did with the xAI management key (#602).
enum TeamChange {
    /// A key that answered, with what it answered.
    Added(String, xai_team::Reading),
    Removed,
}

pub type State = Arc<Shared>;
/// Reads the prefs, and hands an event to the island's windows.
type ReadPrefs = Box<dyn Fn() -> Value + Send>;
type Emit = Box<dyn Fn(&str, Value) + Send>;

fn poke(state: &Shared, change: impl FnOnce(&mut Control)) {
    change(&mut state.control.lock().unwrap());
    state.wake.notify_all();
}

/// Checks Grok's plan now: a turn just ended on a rate limit.
pub(crate) fn check_grok(state: &State) {
    poke(state, |c| c.grok_plan = true);
}

/// When Grok's plan was last read, and when it lets Grok work again if it is
/// spent (`grok_plan::Reading::spent_until`). None without a reading.
pub(crate) fn grok_plan(state: &State, now: Time) -> Option<(Time, Option<Time>)> {
    let (read, spent) = (*state.grok_plan.lock().unwrap())?;
    Some((read, spent.filter(|at| *at > now)))
}

/// Grok's turns, as its hooks tell Sessions (#602): its own ledger lists a
/// turn only once it ended. Woken only when one began, ended or changed.
pub(crate) fn follow_grok_turns(state: &State, sessions: &[crate::sessions::models::Session]) {
    use crate::sessions::models::Provider as Agent;
    let turns: Vec<GrokTurn> = sessions
        .iter()
        .filter(|s| s.provider == Agent::Grok)
        .filter_map(|s| {
            let open = s.phase.is_active() || s.phase.is_waiting();
            let ended = if open { None } else { Some(s.turn_ended_at?) };
            Some(GrokTurn {
                session: s.id.clone(),
                project: s.project.clone(),
                model: s.model.clone().unwrap_or_default(),
                started: s.turn_started?,
                ended,
                completed: !open && s.failed_at.is_none() && s.turn_completed,
            })
        })
        .collect();
    let mut last = state.grok_turns.lock().unwrap();
    if *last == turns {
        return;
    }
    last.clone_from(&turns);
    drop(last);
    poke(state, |c| c.grok_turns = Some(turns));
}

/// The models Grok CLI lists (`grok_plan::models`).
pub(crate) fn grok_models() -> Option<Value> {
    grok_plan::models()
}

/// What a Grok session used so far (`grok::session_total`).
pub(crate) fn grok_session(session: &str) -> Option<(model::Tokens, f64)> {
    grok::session_total(session)
}

#[tauri::command]
pub fn agents_snapshot(state: tauri::State<'_, State>) -> Value {
    let snapshot = state.snapshot.lock().unwrap().clone();
    if snapshot.is_null() {
        empty_snapshot()
    } else {
        snapshot
    }
}

/// The snapshot while nothing was read: a whole one, so the page never meets a missing field.
fn empty_snapshot() -> Value {
    let found = Provider::ALL
        .into_iter()
        .map(|p| (p, files::found(p)))
        .collect();
    serde_json::to_value(summary::Snapshot {
        found,
        ..Default::default()
    })
    .unwrap_or(Value::Null)
}

/// The AI page is on screen: Claude's limits are checked every minute.
#[tauri::command]
pub fn agents_page_visible(state: tauri::State<'_, State>, visible: bool) {
    poke(&state, |c| c.page_visible = visible);
}

#[tauri::command]
pub fn agents_resets_refresh(state: tauri::State<'_, State>, force: bool) {
    poke(&state, |c| c.resets = Some(force || c.resets == Some(true)));
}

/// Checks an added Codex home now, or every one (a card's ⟳, Settings' Check limits).
#[tauri::command]
pub fn agents_codex_refresh(state: tauri::State<'_, State>, id: Option<String>) {
    poke(&state, |c| c.accounts.push(id));
}

/// Checks another Claude account in use now, as from its card (#216).
#[tauri::command]
pub fn agents_claude_account_refresh(state: tauri::State<'_, State>, id: String) {
    poke(&state, |c| c.claude_accounts.push(id));
}

/// Checks Grok's plan and the xAI team now (Settings' Check now, #602).
#[tauri::command]
pub fn agents_grok_refresh(state: tauri::State<'_, State>) {
    poke(&state, |c| c.grok = true);
}

/// Keeps an xAI management key the person pasted, once xAI answered it: in
/// the system's own store, with only the fact that there is one in
/// settings.json. Returns why it could not, or null (#602).
#[tauri::command]
pub async fn agents_xai_key_add(
    app: AppHandle,
    state: tauri::State<'_, State>,
    key: String,
) -> Result<Option<String>, String> {
    let state = state.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let added = xai_team::clean_key(&key)
            .ok_or(xai_team::Failure::InvalidKey)
            .and_then(|key| Ok((xai_team::check(&key, &model::now)?, key)))
            .and_then(|(reading, key)| {
                xai_team::store_key(&app.config().identifier, &key)?;
                Ok((reading, key))
            });
        match added {
            Err(failure) => Ok(Some(failure.key().to_owned())),
            Ok((reading, key)) => {
                let saved =
                    crate::prefs::save_patch(&app, json!({"island": {"agentsGrokTeam": true}}));
                if let Err(error) = saved {
                    // Nothing would ever read it again.
                    let _ = xai_team::forget_key(&app.config().identifier);
                    return Err(error);
                }
                poke(&state, |c| c.team = Some(TeamChange::Added(key, reading)));
                Ok(None)
            }
        }
    })
    .await
    .map_err(|e| e.to_string())?
}

/// Forgets the xAI management key and all it brought (#602). A key the
/// system's store keeps is told as such, and stays in use.
#[tauri::command]
pub async fn agents_xai_key_remove(
    app: AppHandle,
    state: tauri::State<'_, State>,
) -> Result<Option<String>, String> {
    let state = state.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        if let Err(failure) = xai_team::forget_key(&app.config().identifier) {
            return Ok(Some(failure.key().to_owned()));
        }
        let saved = crate::prefs::save_patch(&app, json!({"island": {"agentsGrokTeam": null}}));
        poke(&state, |c| c.team = Some(TeamChange::Removed));
        saved.map(|_| None)
    })
    .await
    .map_err(|e| e.to_string())?
}

/// The usual Codex home and the `.codex-<name>` homes beside it that pass
/// the checks, with new ids; Settings keeps those it does not have.
#[tauri::command]
pub async fn agents_codex_discover(default_name: String) -> Vec<profiles::Profile> {
    tauri::async_runtime::spawn_blocking(move || {
        files::home().map_or_else(Vec::new, |home| {
            profiles::discover(&home, files::codex_home().as_deref(), &default_name)
        })
    })
    .await
    .unwrap_or_default()
}

/// A folder the person picks: its canonical path and suggested name, or
/// `invalid` when it is not a private Codex home; null when they cancel.
#[tauri::command]
pub async fn agents_codex_choose_folder<R: Runtime>(
    app: AppHandle<R>,
    title: String,
    default_name: String,
) -> Value {
    tauri::async_runtime::spawn_blocking(move || {
        use tauri_plugin_dialog::DialogExt;
        let mut builder = app.dialog().file().set_title(title);
        if let Some(home) = files::home() {
            builder = builder.set_directory(home);
        }
        if let Some(window) = app.get_webview_window(crate::settings::LABEL) {
            builder = builder.set_parent(&window);
        }
        let Some(folder) = builder
            .blocking_pick_folder()
            .and_then(|p| p.into_path().ok())
        else {
            return Value::Null;
        };
        match profiles::canonical(&folder.to_string_lossy()) {
            Some(canonical) => json!({
                "name": profiles::suggested_name(&canonical, profiles::usual_home().as_deref(), &default_name),
                "directory": canonical,
            }),
            None => json!({"invalid": true}),
        }
    })
    .await
    .unwrap_or(Value::Null)
}

/// Spends one banked Codex reset. Only the Resets card's confirmed button calls this.
#[tauri::command]
pub async fn agents_resets_redeem(state: tauri::State<'_, State>) -> Result<String, String> {
    let (tx, rx) = channel();
    poke(&state, |c| c.redeem = Some(tx));
    let shared = state.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        rx.recv_timeout(Duration::from_secs(45))
            .unwrap_or_else(|_| {
                // Not started by now, it never starts: the card says it failed.
                shared.control.lock().unwrap().redeem = None;
                "failed".into()
            })
    })
    .await
    .map_err(|e| e.to_string())
}

pub fn start<R: Runtime>(app: AppHandle<R>, state: State) {
    std::thread::Builder::new()
        .name("agent-usage".into())
        .spawn(move || {
            let prefs_app = app.clone();
            let emit_app = app.clone();
            let identifier = app.config().identifier.clone();
            let mut service = Service::new(
                state,
                Box::new(move || prefs_app.state::<crate::prefs::Prefs>().get()),
                Box::new(move |name, payload| {
                    let _ = emit_app.emit(name, payload);
                }),
            );
            service.identifier = Some(identifier);
            service.run();
        })
        .expect("agent usage thread");
}

/// `Openbar.exe --agents-probe <file> [--limits]`: reads every log once,
/// as the island does at launch, and writes the snapshot with where the logs
/// and CLIs were found. `--limits` also asks Claude Code, Codex and Grok for the
/// account limits, and lists every Codex home Settings would find with its
/// own check (`codexHomes`). It never spends a reset and never writes the archive.
pub fn probe_main(path: &str, limits: bool) -> ! {
    let prefs = json!({"island": {"agentsPriceUpdates": false}});
    let state: State = Arc::default();
    let mut service = Service::new(
        state.clone(),
        Box::new(move || prefs.clone()),
        Box::new(|_, _| {}),
    );
    service.persist = false;
    service.settings = Some(settings(&(service.prefs)()));
    let now = model::now();
    service.begin(files::roots(), now);
    let roots: Vec<Value> = files::roots()
        .iter()
        .map(|r| json!({"provider": r.provider, "path": r.path, "exists": r.path.is_dir()}))
        .collect();
    let mut out = json!({
        "roots": roots,
        "logs": service.cursors.len(),
        "records": service.store.records.len(),
        "claudeExecutable": claude::executable(),
        "codexExecutable": codex::executable(),
        "archive": archive::folder(),
        "snapshot": state.snapshot.lock().unwrap().clone(),
    });
    if limits {
        out["claudeCheck"] = match claude::check(&model::now) {
            Ok(l) => json!(
                l.windows
                    .iter()
                    .map(summary::WindowOut::from)
                    .collect::<Vec<_>>()
            ),
            Err(f) => json!(f.key()),
        };
        out["codexCheck"] = match codex::check(&model::now) {
            Ok(s) => {
                json!({"resets": s.available, "windows": s.limits.map(|l| l.windows.iter().map(summary::WindowOut::from).collect::<Vec<_>>())})
            }
            Err(f) => json!(f.key()),
        };
        out["grokCheck"] = match grok_plan::check(&model::now) {
            Ok(r) => {
                json!({"plan": r.plan, "credit": r.credit, "windows": r.windows.iter().map(summary::WindowOut::from).collect::<Vec<_>>()})
            }
            Err(f) => json!(f.key()),
        };
        // Every Codex home Settings would find, each asked as its card would be.
        let homes = files::home().map_or_else(Vec::new, |home| {
            profiles::discover(&home, files::codex_home().as_deref(), "Default")
        });
        out["codexHomes"] = homes
            .iter()
            .map(|p| {
                let check = match profiles::read(p, Default::default(), &model::now) {
                    Ok(r) => json!({"plan": r.plan, "windows": r.limits.windows.iter().map(summary::WindowOut::from).collect::<Vec<_>>()}),
                    Err(f) => json!(f.key()),
                };
                json!({"name": p.name, "directory": p.directory, "check": check})
            })
            .collect();
    }
    let written = std::fs::write(path, serde_json::to_vec_pretty(&out).unwrap_or_default());
    std::process::exit(if written.is_ok() { 0 } else { 1 })
}

/// The section's switches as the island reads them.
#[derive(Clone, Debug, PartialEq)]
struct Settings {
    /// The reader runs: for the AI section, or for Sessions' plan limits.
    enabled: bool,
    /// The AI section itself is on.
    section: bool,
    /// Read only for Sessions' plan limits, with the AI section off: only
    /// Claude's, Codex's and Grok's limits are read, only limits are
    /// published, and only their alerts are told
    /// (NotchSessionLimitsSupport.readsAlone).
    limits_only: bool,
    providers: Vec<Provider>,
    finish_minimum: Option<f64>,
    limit_threshold: Option<f64>,
    daily_budget: Option<f64>,
    price_updates: bool,
    /// Something shows or alerts on plan limits (NotchAgentSupport.limitsInUse).
    limits_without_page: bool,
    limits_card: bool,
    /// The Spend card, which also tells the credit Grok's plan and team have left.
    spend_card: bool,
    /// An xAI management key was added (notchAgentsGrokTeam, #602).
    grok_team: bool,
    /// The Codex homes with cards of their own (notchAgentsCodexProfiles).
    codex_profiles: Vec<profiles::Profile>,
}

impl Settings {
    /// Added Codex homes are checked only while their cards can show, in the
    /// Limits card's place (CodexProfileLimitsService.isEnabled).
    fn checks_accounts(&self) -> bool {
        self.section && self.providers.contains(&Provider::Codex) && self.limits_card
    }

    /// The xAI team is asked about only for the AI section, with Grok on and
    /// a key added: never otherwise (#602).
    fn checks_team(&self) -> bool {
        self.section && self.grok_team && self.providers.contains(&Provider::Grok)
    }
}

/// Whether plan limits are read at all, by the rule the reader runs by: the
/// AI section, or Sessions' plan limits, is on (the phone's /usage, #497).
pub fn reads_limits(prefs: &Value) -> bool {
    settings(prefs).enabled
}

fn settings(prefs: &Value) -> Settings {
    let island = |key: &str| prefs.pointer(&format!("/island/{key}"));
    let flag = |key: &str, default: bool| island(key).and_then(Value::as_bool).unwrap_or(default);
    let number = |key: &str, default: f64| {
        island(key)
            .and_then(Value::as_f64)
            .filter(|n| n.is_finite())
            .unwrap_or(default)
    };
    let hidden_modules = island("hiddenModules")
        .and_then(Value::as_array)
        .is_some_and(|v| v.iter().any(|m| m == "agents"));
    let island_on = flag("enabled", true);
    let section = island_on
        && prefs
            .pointer("/island/sections/agents")
            .and_then(Value::as_bool)
            .unwrap_or(true)
        && !hidden_modules;
    // Sessions shows the plan limits beside its sessions unless turned off.
    let sessions_limits = island_on
        && prefs
            .pointer("/island/sections/sessions")
            .and_then(Value::as_bool)
            .unwrap_or(true)
        && !island("hiddenModules")
            .and_then(Value::as_array)
            .is_some_and(|v| v.iter().any(|m| m == "sessions"))
        && prefs
            .pointer("/sessions/limits")
            .and_then(Value::as_bool)
            .unwrap_or(true);
    let limits_only = !section && sessions_limits;
    let mut providers: Vec<Provider> = Provider::ALL
        .into_iter()
        .filter(|p| {
            prefs
                .pointer(p.pref())
                .and_then(Value::as_bool)
                .unwrap_or(true)
        })
        .collect();
    if providers.is_empty() {
        providers = Provider::ALL.to_vec();
    }
    if limits_only {
        // Grok's plan limit comes from its CLI, not its sessions: none of
        // them is read for it (`begin`).
        let grok = providers.contains(&Provider::Grok);
        providers = vec![Provider::Claude, Provider::Codex];
        if grok {
            providers.push(Provider::Grok);
        }
    }
    let limit_threshold = flag("agentsLimitAlert", true)
        .then(|| number("agentsLimitThreshold", 80.0).clamp(1.0, 100.0));
    let live_limit = flag("agentsLiveActivity", true)
        && island("agentsReadout").and_then(Value::as_str) == Some("limit");
    let hidden_card = |card: &str| {
        island("agentsHiddenCards")
            .and_then(Value::as_array)
            .is_some_and(|v| v.iter().any(|c| c == card))
    };
    Settings {
        enabled: section || sessions_limits,
        section,
        limits_only,
        providers,
        finish_minimum: flag("agentsFinishAlert", true)
            .then(|| number("agentsFinishMinimum", 60.0).clamp(0.0, 3600.0)),
        limit_threshold,
        daily_budget: Some(number("agentsDailyBudget", 0.0)).filter(|b| *b > 0.0),
        price_updates: flag("agentsPriceUpdates", true),
        limits_without_page: limit_threshold.is_some() || live_limit || sessions_limits,
        limits_card: !hidden_card("limits"),
        spend_card: !hidden_card("spend"),
        grok_team: flag("agentsGrokTeam", false),
        codex_profiles: profiles::decode(island("agentsCodexProfiles")),
    }
}

/// What finished in the background.
enum Job {
    Claude(Result<Limits, claude::Failure>),
    Grok(Result<grok_plan::Reading, grok_plan::Failure>),
    /// The xAI management key, read from the system's store (#602).
    TeamKey(Result<Option<String>, xai_team::Failure>, u32),
    /// The xAI team's check, with the key's turn it was made in (#602).
    Team(Result<xai_team::Reading, xai_team::Failure>, u32),
    /// Another Claude account's check, by its id, with its plan (#216).
    OtherClaude(String, Result<Limits, claude::Failure>, Option<String>),
    /// A check's answer, with the redeems that had begun when it started.
    Resets(Result<codex::Summary, codex::Failure>, u32),
    Redeem(
        Result<codex::Outcome, codex::Failure>,
        Option<codex::Summary>,
        Sender<String>,
    ),
    Prices(Option<pricing::PriceList>),
    Account(
        profiles::Check,
        Result<profiles::Reading, profiles::Failure>,
    ),
}

/// Grok's plan limit, asked of its CLI (`grok_plan`).
struct GrokPlan {
    reading: Option<grok_plan::Reading>,
    /// Its limits as the archive kept them, until the plan first answers.
    saved: Option<Limits>,
    failure: Option<grok_plan::Failure>,
    streak: u32,
    attempted: Time,
    checking: bool,
}

impl Default for GrokPlan {
    fn default() -> GrokPlan {
        GrokPlan {
            reading: None,
            saved: None,
            failure: None,
            streak: 0,
            attempted: f64::NEG_INFINITY,
            checking: false,
        }
    }
}

/// The xAI API team whose management key was added (`xai_team`, #602).
struct GrokTeam {
    key: Option<String>,
    /// Counts the keys, so a check made with one that was since replaced or
    /// removed is set aside.
    turn: u32,
    reading: Option<xai_team::Reading>,
    /// Its limit as the archive kept it, until the team first answers.
    saved: Option<Limits>,
    failure: Option<xai_team::Failure>,
    streak: u32,
    attempted: Time,
    /// The key is being read from the store, or the team is being asked for.
    checking: bool,
    /// Check now was pressed while the key was still to be read.
    asked: bool,
}

/// What a check of the xAI team starts with.
#[derive(Debug, PartialEq)]
enum TeamStep {
    /// Its key, from the system's store, which may ask the person to open it.
    ReadKey {
        ask: bool,
    },
    Check(String),
}

impl GrokTeam {
    fn new(turn: u32) -> GrokTeam {
        GrokTeam {
            key: None,
            turn,
            reading: None,
            saved: None,
            failure: None,
            streak: 0,
            attempted: f64::NEG_INFINITY,
            checking: false,
            asked: false,
        }
    }
}

#[derive(Default)]
struct Resets {
    summary: Option<codex::Summary>,
    failure: Option<codex::Failure>,
    checking: bool,
    redeeming: bool,
    attempted: Time,
    /// An attempt that got no answer: its key and credit, kept for a retry.
    pending: Option<(String, Option<String>, Time)>,
    /// Redeems begun, so an older check's answer is set aside.
    redeems: u32,
}

/// A Claude account in use beside the one the limits follow (#216).
#[derive(Clone, Debug)]
struct OtherClaude {
    folder: PathBuf,
    limits: Option<Limits>,
    plan: Option<String>,
    failure: Option<claude::Failure>,
    streak: u32,
    attempted: Time,
    checking: bool,
}

struct Service {
    /// The other Claude accounts in use, by id, checked one at a time.
    claude_others: BTreeMap<String, OtherClaude>,
    state: State,
    prefs: ReadPrefs,
    emit: Emit,
    jobs: (Sender<Job>, Receiver<Job>),
    settings: Option<Settings>,
    running: Option<Vec<Provider>>,
    roots: Vec<Root>,
    store: Store,
    cursors: HashMap<String, Cursor>,
    claude_plan: Option<Plan>,
    claude_org: Option<String>,
    claude_profile_modified: Option<SystemTime>,
    claude_account: Option<Limits>,
    claude_failure: Option<claude::Failure>,
    claude_streak: u32,
    /// When the last account check began; the next is due an interval later.
    claude_attempted: Time,
    claude_checking: bool,
    grok: GrokPlan,
    grok_turns: Vec<GrokTurn>,
    team: GrokTeam,
    /// The app's identifier, which names its secrets; None for the probe and
    /// tests, which have none.
    identifier: Option<String>,
    /// Whether `begin` ran for Sessions alone, which leaves Grok's roots out.
    read_limits_only: bool,
    app_samples: Vec<claude_app::Sample>,
    app_modified: Option<SystemTime>,
    previous_limits: HashMap<Provider, Limits>,
    warned: HashMap<String, (Provider, LimitWindow)>,
    budget_day: Option<chrono::NaiveDate>,
    resets: Resets,
    /// Added Codex homes and their checks, in memory only.
    accounts: profiles::Accounts,
    /// Whether the page showed at the last step, so leaving it is noticed.
    page_was_visible: bool,
    price_due: Time,
    price_checking: bool,
    published: Option<Value>,
    /// Off for the probe, which must not touch the running island's archive.
    persist: bool,
    dirty: bool,
    last_tick: Time,
    last_discovery: Time,
    last_save: Time,
}

/// Grok's limits from one of its readings, without the windows that renewed
/// since; None when none is left.
fn grok_limits(windows: Vec<LimitWindow>, observed_at: Time, now: Time) -> Option<Limits> {
    let reading = Limits {
        provider: Provider::Grok,
        windows,
        observed_at,
        source: model::LimitSource::Account,
    };
    claude::current(Some(&reading), now)
}

fn balance((id, amount, estimated): (&'static str, f64, bool)) -> summary::BalanceOut {
    summary::BalanceOut {
        id,
        provider: Provider::Grok,
        amount,
        estimated,
    }
}

impl Service {
    fn new(state: State, prefs: ReadPrefs, emit: Emit) -> Service {
        Service {
            claude_others: BTreeMap::new(),
            state,
            prefs,
            emit,
            jobs: channel(),
            settings: None,
            running: None,
            roots: vec![],
            store: Store::default(),
            cursors: HashMap::new(),
            claude_plan: None,
            claude_org: None,
            claude_profile_modified: None,
            claude_account: None,
            claude_failure: None,
            claude_streak: 0,
            claude_attempted: f64::NEG_INFINITY,
            claude_checking: false,
            grok: GrokPlan::default(),
            grok_turns: Vec::new(),
            team: GrokTeam::new(0),
            identifier: None,
            read_limits_only: false,
            app_samples: vec![],
            app_modified: None,
            previous_limits: HashMap::new(),
            warned: HashMap::new(),
            budget_day: None,
            resets: Resets::default(),
            accounts: profiles::Accounts::default(),
            page_was_visible: false,
            price_due: 0.0,
            price_checking: false,
            published: None,
            persist: true,
            dirty: true,
            last_tick: 0.0,
            last_discovery: 0.0,
            last_save: 0.0,
        }
    }

    fn run(&mut self) {
        loop {
            self.step(model::now());
            let control = self.state.control.lock().unwrap();
            let _ = self
                .state
                .wake
                .wait_timeout(control, Duration::from_secs_f64(FAST))
                .unwrap();
        }
    }

    fn step(&mut self, now: Time) {
        let settings = settings(&(self.prefs)());
        if !settings.enabled {
            self.settings = Some(settings);
            if self.running.is_some() {
                self.stop(false);
            }
            self.answer_redeem("failed");
            self.accounts.cancel();
            self.state.control.lock().unwrap().accounts.clear();
            return;
        }
        if self.starts_over(&settings) {
            if self.running.is_some() {
                // A provider switched on is read from the start of its logs.
                self.stop(false);
            }
            self.settings = Some(settings.clone());
            self.begin(files::roots(), now);
        }
        self.settings = Some(settings);
        while let Ok(job) = self.jobs.1.try_recv() {
            self.finish(job, now);
        }
        let turns = self.state.control.lock().unwrap().grok_turns.take();
        if let Some(turns) = turns {
            self.follow_turns(turns);
        }
        self.poll(now);
        if now - self.last_tick >= TICK {
            self.tick(now);
        }
        self.schedule(now);
        if self.dirty {
            self.publish(now);
        }
        if now - self.last_save >= SAVE {
            self.save(now);
        }
    }

    /// Another set of agents is read from the start. Sessions alone reads
    /// none of Grok's sessions (`begin`), so going to or from it with Grok on
    /// starts over too.
    fn starts_over(&self, settings: &Settings) -> bool {
        self.running.as_ref() != Some(&settings.providers)
            || (settings.providers.contains(&Provider::Grok)
                && self.read_limits_only != settings.limits_only)
    }

    fn providers(&self) -> &[Provider] {
        self.running.as_deref().unwrap_or(&[])
    }

    fn on(&self, provider: Provider) -> bool {
        self.providers().contains(&provider)
    }

    // MARK: Start and stop (§1.3)

    fn begin(&mut self, roots: Vec<Root>, now: Time) {
        let providers = self
            .settings
            .as_ref()
            .map(|s| s.providers.clone())
            .unwrap_or_default();
        // The cached list's age sets the next download: once a day, not each launch.
        let cached_at = prices::cache_path()
            .and_then(|p| std::fs::metadata(p).ok())
            .map(|m| files::modified(&m));
        self.price_due = self
            .price_due
            .max(cached_at.map_or(0.0, |t| t + prices::INTERVAL));
        // Prices first: the newer of the bundled and the cached list.
        if let Some(list) = pricing::PriceList::newer(
            pricing::PriceList::decode(pricing::BUNDLED.as_bytes()),
            prices::cached(),
        ) {
            pricing::install(list);
        }
        let limits_only = self.settings.as_ref().is_some_and(|s| s.limits_only);
        self.read_limits_only = limits_only;
        self.roots = roots
            .into_iter()
            .filter(|r| providers.contains(&r.provider))
            .filter(|r| !(limits_only && r.provider == Provider::Grok))
            .collect();
        self.running = Some(providers.clone());
        self.store = Store::default();
        self.cursors.clear();
        if let Some(saved) = archive::folder()
            .filter(|_| self.persist)
            .and_then(|d| archive::load(&d, &providers))
        {
            self.store = Store::from_saved(saved.store);
            self.store.reprice();
            let mut lost: HashSet<String> = HashSet::new();
            for cursor in saved.cursors {
                let path = cursor.path.clone();
                match Cursor::restore(cursor) {
                    Some(c) => {
                        self.cursors.insert(path, c);
                    }
                    None => {
                        lost.insert(path);
                    }
                }
            }
            // Logs gone or rewritten give back their records; logs that
            // shared one with them are read again in full.
            let known: HashSet<String> = self.cursors.keys().cloned().collect();
            lost.extend(
                self.store
                    .known_files()
                    .into_iter()
                    .filter(|f| !known.contains(f) && !f.contains('#')),
            );
            let reread = self.store.files_sharing(&lost);
            self.store.forget_files(&reread);
            self.store.forget_files(&lost);
            for path in &reread {
                self.cursors.remove(path);
            }
        }
        self.keep_saved_grok(now);
        self.store.drop_records_before(now - HORIZON);
        self.discover(now, true);
        self.store.close_idle_turns(now, parse::IDLE_TURN);
        let registry = files::registry(&self.roots);
        self.store.close_ended_turns(&registry, true);
        self.read_claude_plan();
        self.read_claude_app(now);
        // History never replays as notices.
        self.store.reports_transitions = true;
        self.previous_limits = self.store.limits.clone();
        if let Some(budget) = self.settings.as_ref().and_then(|s| s.daily_budget)
            && summary::today_cost(&self.store.records, self.providers(), now) >= budget
        {
            self.budget_day = Some(summary::local_day(now));
        }
        self.last_tick = now;
        self.last_discovery = now;
        self.dirty = true;
        self.publish(now);
        self.save(now);
    }

    /// Grok's limits come from two places: what the archive kept of each
    /// stands until that one first answers.
    fn keep_saved_grok(&mut self, now: Time) {
        let Some(saved) = self.store.limits.get(&Provider::Grok).cloned() else {
            return;
        };
        let part = |team: bool| {
            let mut part = saved.clone();
            part.windows
                .retain(|w| (w.id == xai_team::SPENDING) == team);
            (!part.windows.is_empty()).then_some(part)
        };
        self.grok.saved = part(false);
        self.team.saved =
            part(true).filter(|_| self.settings.as_ref().is_some_and(Settings::checks_team));
        self.follow_grok(now);
    }

    /// Clears everything; switching the section off also deletes the archive.
    fn stop(&mut self, keep: bool) {
        if let Some(dir) = archive::folder() {
            if keep {
                self.save(model::now());
            } else if !self.settings.as_ref().is_some_and(|s| s.enabled) {
                archive::remove(&dir);
            }
        }
        self.running = None;
        self.store = Store::default();
        self.cursors.clear();
        self.claude_plan = None;
        self.claude_org = None;
        self.claude_profile_modified = None;
        self.claude_account = None;
        // Asked again at once when reading starts over, as Claude is.
        self.grok = GrokPlan {
            checking: self.grok.checking,
            ..GrokPlan::default()
        };
        self.team = GrokTeam::new(self.team.turn + 1);
        *self.state.grok_plan.lock().unwrap() = None;
        self.app_samples.clear();
        self.app_modified = None;
        self.previous_limits.clear();
        self.warned.clear();
        self.budget_day = None;
        self.published = None;
        let empty = empty_snapshot();
        *self.state.snapshot.lock().unwrap() = empty.clone();
        (self.emit)("agents://snapshot", empty);
    }

    fn save(&mut self, now: Time) {
        self.last_save = now;
        let Some(dir) = archive::folder().filter(|_| self.persist) else {
            return;
        };
        let Some(providers) = self.running.clone() else {
            return;
        };
        let cursors = self
            .cursors
            .values_mut()
            .filter(|c| c.provider.saves_progress() && !c.restarted)
            .filter_map(Cursor::saved)
            .collect();
        let _ = archive::save(
            &dir,
            &archive::Archive {
                version: archive::PARSER_VERSION,
                providers,
                store: self.store.saved(),
                cursors,
            },
        );
    }

    // MARK: Reading

    /// Walks the roots for logs inside the horizon; new and grown ones are read.
    fn discover(&mut self, now: Time, all: bool) {
        self.last_discovery = now;
        for (path, provider) in files::discover(&self.roots, now - HORIZON) {
            let known = self.cursors.get(&path);
            let changed = known.is_none_or(|c| {
                all || if provider == Provider::Grok {
                    // A session folder changes in place: its files' times tell.
                    grok::modified(Path::new(&path)).is_some_and(|m| m > c.modified)
                } else {
                    std::fs::metadata(&path).is_ok_and(|m| {
                        files::modified(&m) != c.modified
                            || (provider != Provider::Opencode && m.len() != c.offset)
                    })
                }
            });
            if changed {
                self.read(&path, provider, now);
            }
        }
    }

    /// Logs written in the last half hour or holding a turn, every 2 s.
    fn poll(&mut self, now: Time) {
        if now - self.last_discovery >= DISCOVERY {
            self.discover(now, false);
            return;
        }
        let hot: Vec<(String, Provider)> = self
            .cursors
            .values()
            .filter(|c| {
                now - c.modified < OPEN_LOG
                    || self.store.turns.contains_key(&c.path)
                    || self
                        .store
                        .turns
                        .keys()
                        .any(|k| k.starts_with(&format!("{}#", c.path)))
            })
            .map(|c| (c.path.clone(), c.provider))
            .collect();
        for (path, provider) in hot {
            self.read(&path, provider, now);
        }
    }

    fn read(&mut self, path: &str, provider: Provider, now: Time) {
        let mut cursor = self
            .cursors
            .remove(path)
            .unwrap_or_else(|| Cursor::new(path, provider));
        let mut lines: Vec<(Vec<parse::Entry>, bool, String)> = Vec::new();
        let horizon = now - HORIZON;
        if provider == Provider::Opencode {
            opencode::read_appended(&mut cursor, horizon, now, &mut |c, line| {
                let entries = parse::parse(provider, line, &mut c.state, now);
                // A subagent session's usage counts toward its parent's turn.
                let file = if c.state.parent_session.is_empty() {
                    format!("{}#{}", c.path, c.state.session)
                } else {
                    format!("{}#{}", c.path, c.state.parent_session)
                };
                lines.push((entries, c.state.parent_session.is_empty(), file));
            });
        } else if provider == Provider::Grok {
            let file = path.to_string();
            grok::read_appended(
                &mut cursor,
                now,
                &grok::executable,
                &grok::run,
                &mut |state, line| {
                    let entries = parse::parse(provider, line, state, now);
                    if !entries.is_empty() {
                        lines.push((entries, true, file.clone()));
                    }
                },
            );
        } else {
            let copilot = provider == Provider::Copilot;
            let keep = move |line: &[u8]| {
                !copilot
                    || parse::first_type(line, 0)
                        .is_some_and(|(t, _)| parse::COPILOT_EVENTS.contains(&t))
            };
            let file = path.to_string();
            cursor.read_appended(&keep, &mut |state, line| {
                let entries = parse::parse(provider, line, state, now);
                if !entries.is_empty() {
                    lines.push((entries, true, file.clone()));
                }
            });
        }
        // A log read again from its start gives its responses again, which
        // count once by their keys; a restarted cursor is only never saved,
        // so the next launch reads that log as rewritten (as on the Mac).
        let modified = cursor.modified;
        let tracks = cursor.tracks_turns();
        let mut parent = cursor.parent.clone();
        if provider == Provider::Codex && !tracks {
            let count = self.cursors.len();
            parent = cursor.codex_parent(
                self.cursors
                    .values()
                    .map(|c| (c.path.as_str(), &c.state, c.modified)),
                count,
            );
        }
        self.cursors.insert(path.to_string(), cursor);
        let mut events = Vec::new();
        for (entries, tracks_line, file) in lines {
            let opencode_parent =
                (provider == Provider::Opencode && !tracks_line).then(|| file.clone());
            let (tracks, parent) = if provider == Provider::Opencode {
                (tracks_line, opencode_parent.as_deref())
            } else {
                (tracks, parent.as_deref())
            };
            if provider == Provider::Opencode
                && entries.iter().any(|e| matches!(e, parse::Entry::Reset))
            {
                self.store.drop_provider(Provider::Opencode);
            }
            events.extend(
                self.store
                    .apply(entries, &file, provider, tracks, parent, modified, now),
            );
            self.dirty = true;
        }
        for event in events {
            self.report(event);
        }
        if self.dirty {
            self.check_limits();
        }
    }

    // MARK: Ticks

    fn tick(&mut self, now: Time) {
        self.last_tick = now;
        self.store.close_idle_turns(now, parse::IDLE_TURN);
        self.store.close_settled_turns(now);
        let registry = files::registry(&self.roots);
        self.store.close_ended_turns(&registry, false);
        self.store.drop_records_before(now - HORIZON);
        self.read_claude_plan();
        self.read_claude_app(now);
        self.report_renewals(now);
        self.check_limits();
        // A log removed while its turn ran ends that turn without a notice.
        let gone: Vec<String> = self
            .cursors
            .keys()
            .filter(|p| !Path::new(p).exists())
            .cloned()
            .collect();
        for path in gone {
            self.cursors.remove(&path);
            self.store.forget_file(&path);
        }
        // The clock moves the snapshot: days, the last half hour, Claude's block.
        self.dirty = true;
    }

    /// Starts background checks that are due.
    fn schedule(&mut self, now: Time) {
        let (page, resets_request, redeem, asked, asked_claude, asked_grok, asked_plan, team) = {
            let mut c = self.state.control.lock().unwrap();
            (
                c.page_visible,
                c.resets.take(),
                c.redeem.take(),
                std::mem::take(&mut c.accounts),
                std::mem::take(&mut c.claude_accounts),
                std::mem::take(&mut c.grok),
                std::mem::take(&mut c.grok_plan),
                c.team.take(),
            )
        };
        let Some(settings) = self.settings.clone() else {
            return;
        };
        self.schedule_accounts(&settings, page, asked, now);
        self.schedule_other_claude(&settings, page, asked_claude, now);
        // Claude's account check (§2.2).
        let in_use = settings.limits_without_page || (page && settings.limits_card);
        // Measured from the last attempt with the page as it is now, so opening
        // the page brings a check due after a minute forward at once.
        let due =
            self.claude_attempted + claude::interval(self.claude_failure, self.claude_streak, page);
        if self.on(Provider::Claude) && in_use && !self.claude_checking && now >= due {
            self.claude_attempted = now;
            self.claude_checking = true;
            let tx = self.jobs.0.clone();
            std::thread::spawn(move || {
                let _ = tx.send(Job::Claude(claude::check(&model::now)));
            });
        }
        // Grok's plan limit, as often as Claude's. The Spend card tells its credit.
        let asked_plan = asked_plan || asked_grok;
        let grok_in_use = in_use || (page && settings.spend_card) || asked_plan;
        let due =
            self.grok.attempted + grok_plan::interval(self.grok.failure, self.grok.streak, page);
        if self.on(Provider::Grok)
            && grok_in_use
            && !self.grok.checking
            && (now >= due || asked_plan)
        {
            self.grok.attempted = now;
            self.grok.checking = true;
            // Settings shows a check it asked for.
            self.dirty |= asked_grok;
            let tx = self.jobs.0.clone();
            std::thread::spawn(move || {
                let _ = tx.send(Job::Grok(grok_plan::check(&model::now)));
            });
        }
        self.schedule_team(&settings, page, asked_grok, team, now);
        // Codex's banked resets (§3.4).
        if let Some(force) = resets_request {
            let settled = matches!(
                self.resets.failure,
                None | Some(codex::Failure::NeedsSignIn | codex::Failure::Outdated)
            );
            let fresh = now - self.resets.attempted
                < if settled {
                    codex::FRESHNESS
                } else {
                    codex::RETRY_AFTER
                };
            if self.on(Provider::Codex)
                && !self.resets.checking
                && !self.resets.redeeming
                && (force || !fresh)
            {
                self.resets.checking = true;
                self.resets.attempted = now;
                self.dirty = true;
                let tx = self.jobs.0.clone();
                let redeems = self.resets.redeems;
                std::thread::spawn(move || {
                    let _ = tx.send(Job::Resets(codex::check(&model::now), redeems));
                });
            }
        }
        if let Some(reply) = redeem {
            self.redeem(reply, now);
        }
        if settings.price_updates && !self.price_checking && now >= self.price_due {
            self.price_checking = true;
            let tx = self.jobs.0.clone();
            std::thread::spawn(move || {
                let _ = tx.send(Job::Prices(prices::download()));
            });
        }
    }

    /// The xAI team whose key was added (#602): its key first, from the
    /// system's store, then its money, while the page or an alert uses it.
    fn schedule_team(
        &mut self,
        settings: &Settings,
        page: bool,
        asked: bool,
        change: Option<TeamChange>,
        now: Time,
    ) {
        if let Some(change) = change {
            self.team = GrokTeam::new(self.team.turn + 1);
            if let TeamChange::Added(key, reading) = change {
                self.team.key = Some(key);
                self.team.attempted = now;
                self.team.reading = Some(reading);
            }
            self.follow_grok(now);
        }
        if !settings.checks_team() {
            // Turned off, or its key removed: nothing of it stays.
            if self.team.key.is_some()
                || self.team.reading.is_some()
                || self.team.saved.is_some()
                || self.team.failure.is_some()
            {
                self.team = GrokTeam::new(self.team.turn + 1);
                self.follow_grok(now);
            }
            return;
        }
        let Some(identifier) = self.identifier.clone() else {
            return;
        };
        let alerts = settings.limit_threshold.is_some();
        let Some(step) = self.team_step(page, alerts, asked, now) else {
            return;
        };
        let tx = self.jobs.0.clone();
        let turn = self.team.turn;
        std::thread::spawn(move || {
            let _ = tx.send(match step {
                TeamStep::Check(key) => Job::Team(xai_team::check(&key, &model::now), turn),
                TeamStep::ReadKey { ask } => {
                    Job::TeamKey(xai_team::stored_key(&identifier, ask), turn)
                }
            });
        });
    }

    /// What to do about the xAI team now, marked as begun; None while it is
    /// under way, not due or of use to nothing.
    fn team_step(&mut self, page: bool, alerts: bool, asked: bool, now: Time) -> Option<TeamStep> {
        let team = &mut self.team;
        if team.checking {
            // The key comes first: the team is asked about once it is here.
            team.asked |= asked && team.key.is_none();
            return None;
        }
        let asked = std::mem::take(&mut team.asked) || asked;
        let due = team.attempted + xai_team::interval(team.failure, team.streak, page);
        if !(page || alerts || asked) || (now < due && !asked) {
            return None;
        }
        team.checking = true;
        self.dirty = true;
        Some(match team.key.clone() {
            Some(key) => {
                team.attempted = now;
                TeamStep::Check(key)
            }
            None => {
                team.asked = asked;
                // The first time, or when the person presses Check now: a
                // store left locked is not asked about again and again.
                TeamStep::ReadKey {
                    ask: asked || team.failure.is_none(),
                }
            }
        })
    }

    /// Grok's limits, from its plan and its API team: each one's last
    /// reading stands while the other fails, and what the archive kept of it
    /// until it first answers. The plan, read more often, says how old they
    /// are.
    fn follow_grok(&mut self, now: Time) {
        *self.state.grok_plan.lock().unwrap() = self
            .grok
            .reading
            .as_ref()
            .map(|r| (r.observed_at, r.spent_until()));
        let plan = match &self.grok.reading {
            Some(r) => grok_limits(r.windows.clone(), r.observed_at, now),
            None => claude::current(self.grok.saved.as_ref(), now),
        };
        let team = match &self.team.reading {
            Some(r) => grok_limits(r.spending.iter().cloned().collect(), r.observed_at, now),
            None => claude::current(self.team.saved.as_ref(), now),
        };
        let both = match (plan, team) {
            (Some(mut plan), Some(team)) => {
                plan.windows.extend(team.windows);
                Some(plan)
            }
            (plan, team) => plan.or(team),
        };
        match both {
            Some(limits) => {
                self.store.set_limits(limits);
                self.check_limits();
            }
            None => {
                self.store.limits.remove(&Provider::Grok);
            }
        }
        self.dirty = true;
    }

    /// The other Claude accounts in use, as often as the main one and one at
    /// a time, only while sessions of more than one account are listed.
    fn schedule_other_claude(
        &mut self,
        settings: &Settings,
        page: bool,
        asked: Vec<String>,
        now: Time,
    ) {
        let folders = crate::sessions::accounts::in_use_folders();
        let primary = claude::account_id(claude::account_dir().as_deref());
        let others: BTreeMap<String, PathBuf> = if folders.len() > 1 {
            folders
                .into_iter()
                .filter(|(id, _)| Some(id) != primary.as_ref())
                .collect()
        } else {
            BTreeMap::new()
        };
        let before = self.claude_others.len();
        self.claude_others.retain(|id, _| others.contains_key(id));
        for (id, folder) in &others {
            self.claude_others
                .entry(id.clone())
                .or_insert_with(|| OtherClaude {
                    folder: folder.clone(),
                    limits: None,
                    plan: None,
                    failure: None,
                    streak: 0,
                    attempted: f64::NEG_INFINITY,
                    checking: false,
                });
        }
        if self.claude_others.len() != before {
            self.dirty = true;
        }
        for id in asked {
            if let Some(other) = self.claude_others.get_mut(&id).filter(|o| !o.checking) {
                other.attempted = f64::NEG_INFINITY;
            }
        }
        let in_use = settings.limits_without_page || (page && settings.limits_card);
        if !self.on(Provider::Claude) || !in_use || self.claude_others.values().any(|o| o.checking)
        {
            return;
        }
        let due = self
            .claude_others
            .iter()
            .find(|(_, o)| now >= o.attempted + claude::interval(o.failure, o.streak, page))
            .map(|(id, o)| (id.clone(), o.folder.clone()));
        let Some((id, folder)) = due else {
            return;
        };
        if let Some(other) = self.claude_others.get_mut(&id) {
            other.attempted = now;
            other.checking = true;
        }
        self.dirty = true;
        let tx = self.jobs.0.clone();
        std::thread::spawn(move || {
            let dir = claude::dir_of(&folder);
            let result = claude::check_in(dir.clone(), &model::now);
            let plan = claude::plan_in(dir.as_deref());
            let _ = tx.send(Job::OtherClaude(id, result, plan));
        });
    }

    /// Added Codex homes: those due while the page shows, and those asked for.
    fn schedule_accounts(
        &mut self,
        settings: &Settings,
        page: bool,
        asked: Vec<Option<String>>,
        now: Time,
    ) {
        let mut changed = self.accounts.synchronize(&settings.codex_profiles);
        if !settings.checks_accounts() {
            changed |= self.accounts.cancel();
        } else {
            if page {
                changed |= self.accounts.refresh(None, false, now);
            }
            for id in asked {
                changed |= self.accounts.refresh(id.as_deref(), true, now);
            }
        }
        if self.page_was_visible && !page {
            changed |= self.accounts.page_hidden();
        }
        self.page_was_visible = page;
        if let Some(check) = self.accounts.next(now) {
            let tx = self.jobs.0.clone();
            std::thread::spawn(move || {
                let result = profiles::read(&check.profile, check.cancelled.clone(), &model::now);
                let _ = tx.send(Job::Account(check, result));
            });
        }
        self.dirty |= changed;
    }

    /// Spends the reset that expires first; a retry within ten minutes of an
    /// unanswered attempt reuses its key, so it never spends twice.
    fn redeem(&mut self, reply: Sender<String>, now: Time) {
        let available = self.resets.summary.as_ref().map_or(0, |s| s.available);
        if self.resets.redeeming || available <= 0 || !self.on(Provider::Codex) {
            let _ = reply.send("failed".into());
            return;
        }
        let first = self
            .resets
            .summary
            .as_ref()
            .and_then(|s| s.credits.first().map(|c| c.id.clone()));
        let attempt = match self.resets.pending.take() {
            Some(pending) if now - pending.2 < codex::RETRY_WINDOW => pending,
            _ => (codex::uuid(), first, now),
        };
        self.resets.pending = Some(attempt.clone());
        self.resets.redeeming = true;
        self.resets.redeems += 1;
        self.dirty = true;
        let tx = self.jobs.0.clone();
        std::thread::spawn(move || {
            let (outcome, summary) = codex::redeem(attempt.1.as_deref(), &attempt.0, &model::now);
            let _ = tx.send(Job::Redeem(outcome, summary, reply));
        });
    }

    fn answer_redeem(&mut self, outcome: &str) {
        if let Some(reply) = self.state.control.lock().unwrap().redeem.take() {
            let _ = reply.send(outcome.into());
        }
    }

    fn finish(&mut self, job: Job, now: Time) {
        match job {
            Job::OtherClaude(id, result, plan) => {
                if let Some(other) = self.claude_others.get_mut(&id) {
                    other.checking = false;
                    other.plan = plan;
                    match result {
                        Ok(limits) => {
                            other.limits = Some(limits);
                            other.failure = None;
                            other.streak = 0;
                        }
                        Err(failure) => {
                            if failure == claude::Failure::NeedsSignIn {
                                other.limits = None;
                            }
                            other.streak = if failure == claude::Failure::Unreachable {
                                other.streak + 1
                            } else {
                                0
                            };
                            other.failure = Some(failure);
                        }
                    }
                }
                self.dirty = true;
            }
            Job::Claude(result) => {
                self.claude_checking = false;
                match result {
                    Ok(limits) => {
                        self.claude_failure = None;
                        self.claude_streak = 0;
                        self.claude_account = Some(limits);
                        self.read_claude_app(now);
                        self.check_limits();
                    }
                    Err(failure) => {
                        self.claude_streak = if failure == claude::Failure::Unreachable {
                            self.claude_streak + 1
                        } else {
                            0
                        };
                        self.claude_failure = Some(failure);
                    }
                }
            }
            Job::Grok(result) => {
                self.grok.checking = false;
                match result {
                    // Turned off while it was asked: nothing of it shows.
                    _ if !self.on(Provider::Grok) => {}
                    Ok(reading) => {
                        self.grok.failure = None;
                        self.grok.streak = 0;
                        self.grok.saved = None;
                        self.grok.reading = Some(reading);
                    }
                    Err(failure) => {
                        let passing = matches!(
                            failure,
                            grok_plan::Failure::Unreachable | grok_plan::Failure::Refused
                        );
                        self.grok.streak = if passing { self.grok.streak + 1 } else { 0 };
                        self.grok.failure = Some(failure);
                        // Signed out, or no plan any more: the last reading is
                        // not this account's. One that did not answer keeps it
                        // until its windows renew, as Claude's (`claude::current`),
                        // and its credit for a day.
                        let kept = passing
                            && self.grok.reading.as_ref().is_some_and(|r| {
                                (r.credit.is_some() && now - r.observed_at < DAY)
                                    || grok_limits(r.windows.clone(), r.observed_at, now).is_some()
                            });
                        if !kept {
                            self.grok.reading = None;
                        }
                        if !passing {
                            self.grok.saved = None;
                        }
                    }
                }
                self.follow_grok(now);
            }
            // The key was replaced or removed meanwhile: not its answer.
            Job::TeamKey(_, turn) | Job::Team(_, turn) if turn != self.team.turn => {}
            Job::TeamKey(key, _) => {
                self.team.checking = false;
                self.dirty = true;
                match key {
                    // Asked about at once.
                    Ok(Some(key)) => {
                        self.team.failure = None;
                        self.team.key = Some(key);
                        self.team.attempted = f64::NEG_INFINITY;
                    }
                    other => {
                        self.team.attempted = now;
                        self.team.asked = false;
                        // A store that did not open may have it all the same.
                        let gone = other.is_ok();
                        self.team.failure = Some(other.err().unwrap_or(xai_team::Failure::NoKey));
                        if gone {
                            self.team.saved = None;
                            self.follow_grok(now);
                        }
                    }
                }
            }
            Job::Team(result, _) => {
                self.team.checking = false;
                match result {
                    Ok(reading) => {
                        self.team.failure = None;
                        self.team.streak = 0;
                        self.team.saved = None;
                        self.team.reading = Some(reading);
                    }
                    Err(failure) => {
                        self.team.streak = if failure.passing() {
                            self.team.streak + 1
                        } else {
                            0
                        };
                        self.team.failure = Some(failure);
                        // A key that no longer opens the team's billing takes
                        // its reading along; one that got no answer keeps it a day.
                        let old = self
                            .team
                            .reading
                            .as_ref()
                            .is_some_and(|r| now - r.observed_at >= DAY);
                        if !failure.passing() || old {
                            self.team.reading = None;
                            self.team.saved = None;
                        }
                    }
                }
                self.follow_grok(now);
            }
            Job::Resets(result, redeems) => {
                self.resets.checking = false;
                // A check that began before a redeem would bring back the count it spent.
                match result {
                    _ if redeems != self.resets.redeems => {}
                    Ok(summary) => self.accept_resets(summary),
                    Err(failure) => self.fail_resets(failure),
                }
            }
            Job::Redeem(outcome, summary, reply) => {
                self.resets.redeeming = false;
                let answer = match outcome {
                    Ok(outcome) => {
                        self.resets.pending = None;
                        outcome.key()
                    }
                    // No outcome came back: the use may have happened on the
                    // way, so the attempt keeps its key.
                    Err(codex::Failure::Unreachable | codex::Failure::Refused) => "failed",
                    Err(failure) => {
                        self.resets.pending = None;
                        self.fail_resets(failure);
                        "failed"
                    }
                };
                let _ = reply.send(answer.into());
                match summary {
                    Some(summary) => self.accept_resets(summary),
                    None => poke(&self.state, |c| c.resets = Some(true)),
                }
            }
            Job::Account(check, result) => {
                self.accounts.finish(&check, result);
            }
            Job::Prices(list) => {
                self.price_checking = false;
                match list {
                    Some(list) => {
                        self.price_due = now + prices::INTERVAL;
                        let current = pricing::list();
                        if let Some(newer) =
                            pricing::PriceList::newer(Some((*current).clone()), Some(list))
                            && pricing::install(newer)
                        {
                            self.store.reprice();
                        }
                    }
                    None => self.price_due = now + prices::RETRY,
                }
            }
        }
        self.dirty = true;
    }

    fn accept_resets(&mut self, summary: codex::Summary) {
        self.resets.failure = None;
        self.resets.attempted = summary.checked_at;
        if let Some(limits) = summary.limits.clone() {
            self.store.update_limits(limits);
            self.check_limits();
        }
        self.resets.summary = Some(summary);
    }

    fn fail_resets(&mut self, failure: codex::Failure) {
        self.resets.failure = Some(failure);
        // A lost or refused reply leaves the last count standing.
        if !matches!(
            failure,
            codex::Failure::Unreachable | codex::Failure::Refused
        ) {
            self.resets.summary = None;
        }
    }

    // MARK: Claude's plan and limits

    /// Re-read only when `.claude.json` changes; only `oauthAccount` is kept.
    fn read_claude_plan(&mut self) {
        if !self.on(Provider::Claude) {
            return;
        }
        let path = claude::profile_path();
        let modified = path
            .as_ref()
            .and_then(|p| std::fs::metadata(p).ok())
            .and_then(|m| m.modified().ok());
        if modified == self.claude_profile_modified && modified.is_some() {
            return;
        }
        self.claude_profile_modified = modified;
        let profile = claude::read_profile();
        if !profile.signed_in {
            self.claude_plan = None;
            self.claude_org = None;
            self.claude_account = None;
            self.store.limits.remove(&Provider::Claude);
            return;
        }
        if profile.organization != self.claude_org {
            self.claude_account = None;
            self.store.limits.remove(&Provider::Claude);
        }
        self.claude_org = profile.organization.clone();
        self.claude_plan = pricing::claude_plan(
            profile.organization_type.as_deref(),
            profile.rate_limit_tier.as_deref(),
            &pricing::list(),
        );
        self.dirty = true;
    }

    /// The Claude app's readings, placed at `now`; the account reading wins
    /// while it is under half an hour old.
    fn read_claude_app(&mut self, now: Time) {
        if !self.on(Provider::Claude) {
            return;
        }
        let path = claude_app::history_path();
        let modified = path
            .as_ref()
            .and_then(|p| std::fs::metadata(p).ok())
            .and_then(|m| m.modified().ok());
        if modified != self.app_modified {
            self.app_modified = modified;
            self.app_samples = path
                .filter(|_| modified.is_some())
                .and_then(|p| std::fs::read(p).ok())
                .and_then(|b| claude_app::samples(&b))
                .unwrap_or_default();
        }
        let start = claude_app::last_check(&self.app_samples, self.claude_org.as_deref()).and_then(
            |reading| {
                let recent: Vec<&model::Record> = self
                    .store
                    .records
                    .iter()
                    .filter(|r| {
                        r.provider == Provider::Claude
                            && r.date <= reading
                            && reading - r.date < 86_400.0
                    })
                    .collect();
                summary::current_block(&recent, reading).map(|b| b.0)
            },
        );
        let desktop = claude_app::limits(&self.app_samples, now, start, self.claude_org.as_deref());
        let account = claude::current(self.claude_account.as_ref(), now);
        let recent = account
            .clone()
            .filter(|a| now - a.observed_at < claude_app::FRESHNESS);
        let latest = recent.or_else(|| {
            [desktop, account]
                .into_iter()
                .flatten()
                .max_by(|a, b| a.observed_at.total_cmp(&b.observed_at))
        });
        match latest {
            Some(limits) => self.store.set_limits(limits),
            None => {
                self.store.limits.remove(&Provider::Claude);
            }
        }
        self.dirty = true;
    }

    // MARK: Alerts (§9)

    fn check_limits(&mut self) {
        if !self.store.reports_transitions {
            return;
        }
        let threshold = self
            .settings
            .as_ref()
            .and_then(|s| s.limit_threshold)
            .unwrap_or(80.0);
        let mut events = Vec::new();
        for (provider, limits) in &self.store.limits {
            for window in summary::crossings(self.previous_limits.get(provider), limits, threshold)
            {
                self.warned
                    .insert(window.id.clone(), (*provider, window.clone()));
                events.push(Event::LimitWarning {
                    provider: *provider,
                    window,
                });
            }
        }
        // A banked reset renews a warned window before its time.
        let renewed: Vec<String> = self
            .warned
            .iter()
            .filter(|(id, (provider, before))| {
                self.store.limits.get(provider).is_some_and(|reading| {
                    reading.windows.iter().any(|w| {
                        &w.id == *id
                            && w.used_percent < threshold
                            && summary::renewed(before, w, reading.observed_at)
                    })
                })
            })
            .map(|(id, _)| id.clone())
            .collect();
        for id in renewed {
            if let Some((provider, _)) = self.warned.remove(&id)
                && let Some(window) = self
                    .store
                    .limits
                    .get(&provider)
                    .and_then(|l| l.windows.iter().find(|w| w.id == id))
                    .cloned()
            {
                events.push(Event::LimitReset { provider, window });
            }
        }
        self.previous_limits = self.store.limits.clone();
        for event in events {
            self.report(event);
        }
    }

    fn report_renewals(&mut self, now: Time) {
        let due: Vec<String> = self
            .warned
            .iter()
            .filter(|(_, (_, w))| w.resets_at.is_some_and(|r| r <= now))
            .map(|(id, _)| id.clone())
            .collect();
        for id in due {
            if let Some((provider, window)) = self.warned.remove(&id) {
                self.report(Event::LimitReset { provider, window });
            }
        }
    }

    /// Filters by the person's choices, then hands the event to the island.
    fn report(&self, event: Event) {
        let Some(settings) = &self.settings else {
            return;
        };
        // Read for Sessions alone, only the limits speak.
        if settings.limits_only
            && matches!(event, Event::Finished { .. } | Event::BudgetReached { .. })
        {
            return;
        }
        let payload = match event {
            Event::Finished {
                provider,
                duration,
                cost,
                tokens,
                project,
            } => {
                let Some(minimum) = settings
                    .finish_minimum
                    .filter(|m| duration >= *m && self.on(provider))
                else {
                    return;
                };
                let _ = minimum;
                json!({"kind": "finished", "provider": provider, "duration": duration, "cost": cost, "tokens": tokens, "project": project})
            }
            Event::LimitWarning { provider, window } | Event::LimitReset { provider, window }
                if settings.limit_threshold.is_none() || !self.on(provider) =>
            {
                let _ = (provider, window);
                return;
            }
            Event::LimitWarning { provider, window } => {
                json!({"kind": "limitWarning", "provider": provider, "window": summary::WindowOut::from(&window)})
            }
            Event::LimitReset { provider, window } => {
                json!({"kind": "limitReset", "provider": provider, "window": summary::WindowOut::from(&window)})
            }
            Event::BudgetReached { spent, budget } => {
                if settings.daily_budget.is_none() {
                    return;
                }
                json!({"kind": "budgetReached", "spent": spent, "budget": budget})
            }
        };
        (self.emit)("agents://event", payload);
    }

    // MARK: Grok's turns

    /// Takes the turns Sessions tells, and says which finished.
    fn follow_turns(&mut self, turns: Vec<GrokTurn>) {
        let finished: Vec<Event> = turns
            .iter()
            .filter(|turn| {
                turn.completed
                    && self.grok_turns.iter().any(|was| {
                        was.ended.is_none()
                            && was.session == turn.session
                            && (was.started - turn.started).abs() < 1.0
                    })
            })
            .filter_map(|turn| {
                Some(Event::Finished {
                    provider: Provider::Grok,
                    duration: (turn.ended? - turn.started).max(0.0),
                    // Grok tells what the turn used a moment later.
                    cost: 0.0,
                    tokens: 0,
                    project: turn.project.clone(),
                })
            })
            .collect();
        self.grok_turns = turns;
        self.dirty = true;
        for event in finished {
            self.report(event);
        }
    }

    fn grok_live(&self, now: Time) -> impl Iterator<Item = model::LiveSession> + '_ {
        self.grok_turns
            .iter()
            .filter(|turn| turn.ended.is_none())
            .map(move |turn| model::LiveSession {
                id: turn.session.clone(),
                provider: Provider::Grok,
                started: turn.started,
                last_activity: now,
                model: turn.model.clone(),
                project: turn.project.clone(),
                tokens: model::Tokens::default(),
                cost: 0.0,
            })
    }

    // MARK: Publishing

    fn snapshot(&self, now: Time) -> summary::Snapshot {
        let mut plans = HashMap::new();
        if let Some(plan) = &self.claude_plan {
            plans.insert(Provider::Claude, plan.clone());
        }
        if let Some(plan) = pricing::codex_plan(self.store.codex_plan.as_deref(), &pricing::list())
        {
            plans.insert(Provider::Codex, plan);
        }
        if let Some(name) = self.grok.reading.as_ref().and_then(|r| r.plan.as_ref()) {
            plans.insert(
                Provider::Grok,
                Plan {
                    name: name.clone(),
                    monthly_price: None,
                },
            );
        }
        // For Sessions alone, nothing but the limits: no turn at work, spend
        // or history reaches the island while the AI section is off.
        let limits_only = self.settings.as_ref().is_some_and(|s| s.limits_only);
        let mut s = summary::snapshot(summary::Inputs {
            records: if limits_only {
                &[]
            } else {
                &self.store.records
            },
            limits: &self.store.limits,
            live: if limits_only {
                Vec::new()
            } else {
                let mut live = self.store.live();
                live.extend(self.grok_live(now));
                live
            },
            plans: &plans,
            providers: self.providers(),
            now,
        });
        s.found = Provider::ALL
            .into_iter()
            .map(|p| (p, files::found(p)))
            .collect();
        s.claude = summary::ClaudeStatus {
            account_at: self
                .claude_account
                .as_ref()
                .map(|l| (l.observed_at * 1000.0).round()),
            app_at: claude_app::last_check(&self.app_samples, self.claude_org.as_deref())
                .map(|t| (t * 1000.0).round()),
            app_installed: claude_app::installed(),
            failure: self.claude_failure.map(claude::Failure::key),
        };
        if self.on(Provider::Grok) {
            let ms = |t: Time| (t * 1000.0).round();
            let settings = self.settings.as_ref();
            s.grok = summary::GrokStatus {
                checked_at: self.grok.reading.as_ref().map(|r| ms(r.observed_at)),
                failure: self.grok.failure.map(grok_plan::Failure::key),
                checking: self.grok.checking,
                team: summary::TeamOut {
                    added: settings.is_some_and(|s| s.grok_team),
                    checking: self.team.checking,
                    checked_at: self.team.reading.as_ref().map(|r| ms(r.observed_at)),
                    failure: self.team.failure.map(xai_team::Failure::key),
                },
            };
            if !limits_only {
                let plan = self.grok.reading.as_ref().and_then(|r| r.credit);
                s.balances
                    .extend(plan.map(|amount| ("grok.plan", amount, false)).map(balance));
                s.balances.extend(
                    self.team
                        .reading
                        .as_ref()
                        .map(|r| ("grok.team", r.credit, r.credit_is_posted))
                        .map(balance),
                );
            }
            // Credit or a key is something of Grok's to show, without a session or a limit.
            let team = settings.is_some_and(Settings::checks_team);
            if (!s.balances.is_empty() || team) && !s.seen.contains(&Provider::Grok) {
                s.seen.push(Provider::Grok);
                s.seen.sort();
            }
        }
        let r = &self.resets;
        s.resets = summary::ResetsOut {
            checking: r.checking || r.redeeming,
            count: r.summary.as_ref().map(|s| s.available),
            credits: r
                .summary
                .as_ref()
                .map(|s| {
                    s.credits
                        .iter()
                        .map(|c| summary::CreditOut {
                            id: c.id.clone(),
                            expires_at: c.expires_at.map(|t| (t * 1000.0).round()),
                        })
                        .collect()
                })
                .unwrap_or_default(),
            failure: r.failure.map(codex::Failure::key),
            checked_at: r.summary.as_ref().map(|s| (s.checked_at * 1000.0).round()),
        };
        s.codex_accounts = self
            .accounts
            .list
            .iter()
            .map(|a| summary::AccountOut {
                id: a.profile.id.clone(),
                name: a.profile.name.clone(),
                limits: a.current_limits(now).as_ref().map(summary::LimitsOut::from),
                plan: a.plan.clone(),
                checking: a.checking,
                failure: a.failure.map(profiles::Failure::key),
            })
            .collect();
        let home = files::home();
        let mut others: Vec<summary::AccountOut> = self
            .claude_others
            .iter()
            .map(|(id, o)| summary::AccountOut {
                id: id.clone(),
                name: home
                    .as_deref()
                    .map(|h| crate::sessions::accounts::display_name(id, h))
                    .unwrap_or_else(|| id.clone()),
                limits: claude::current(o.limits.as_ref(), now)
                    .as_ref()
                    .map(summary::LimitsOut::from),
                plan: o.plan.clone(),
                checking: o.checking,
                failure: o.failure.map(claude::Failure::key),
            })
            .collect();
        others.sort_by(|a, b| a.name.cmp(&b.name));
        s.claude_accounts = others;
        s.claude_account_id = claude::account_id(claude::account_dir().as_deref());
        s.claude_account_name = match (&s.claude_account_id, &home) {
            (Some(id), Some(home)) if !s.claude_accounts.is_empty() => {
                Some(crate::sessions::accounts::display_name(id, home))
            }
            _ => None,
        };
        s.price_day = pricing::list().updated.clone();
        s
    }

    fn publish(&mut self, now: Time) {
        self.dirty = false;
        let snapshot = self.snapshot(now);
        self.check_budget(snapshot.periods.today.total.cost, now);
        let mut value = serde_json::to_value(&snapshot).unwrap_or(Value::Null);
        // The time it was built alone is no change.
        let stamp = value.as_object_mut().and_then(|o| o.remove("now"));
        if self.published.as_ref() == Some(&value) {
            return;
        }
        self.published = Some(value.clone());
        if let (Some(object), Some(stamp)) = (value.as_object_mut(), stamp) {
            object.insert("now".into(), stamp);
        }
        *self.state.snapshot.lock().unwrap() = value.clone();
        (self.emit)("agents://snapshot", value);
    }

    fn check_budget(&mut self, spent: f64, now: Time) {
        let Some(budget) = self.settings.as_ref().and_then(|s| s.daily_budget) else {
            return;
        };
        let today = summary::local_day(now);
        if !self.store.reports_transitions || spent < budget || self.budget_day == Some(today) {
            return;
        }
        self.budget_day = Some(today);
        self.report(Event::BudgetReached { spent, budget });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Harness {
        service: Service,
        events: Arc<Mutex<Vec<(String, Value)>>>,
    }

    fn harness(prefs: Value) -> Harness {
        let events = Arc::new(Mutex::new(Vec::new()));
        let sink = events.clone();
        let mut service = Service::new(
            Arc::new(Shared::default()),
            Box::new(move || prefs.clone()),
            Box::new(move |name, payload| sink.lock().unwrap().push((name.into(), payload))),
        );
        // Tests never touch the person's real archive in %LOCALAPPDATA%.
        service.persist = false;
        Harness { service, events }
    }

    #[test]
    fn a_rewritten_log_keeps_its_history_and_its_turn() {
        let dir = std::env::temp_dir().join(format!("openbar-restart-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let projects = dir.join("projects").join("p");
        std::fs::create_dir_all(&projects).unwrap();
        let log = projects.join("s.jsonl");
        let now = model::now();
        let iso = |t: Time| {
            chrono::DateTime::from_timestamp_millis((t * 1000.0) as i64)
                .unwrap()
                .to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
        };
        let reply = |id: &str, t: Time, stop: &str| {
            format!(
                "{{\"type\":\"assistant\",\"timestamp\":\"{}\",\"requestId\":\"{id}\",\"message\":{{\"id\":\"{id}\",\"model\":\"claude-opus-5-5\",\"stop_reason\":\"{stop}\",\"usage\":{{\"output_tokens\":10}}}}}}\n",
                iso(t)
            )
        };
        let prompt = format!(
            "{{\"type\":\"user\",\"timestamp\":\"{}\",\"message\":{{\"content\":\"go\"}}}}\n",
            iso(now - 300.0)
        );
        std::fs::write(
            &log,
            format!(
                "{prompt}{}{}",
                reply("a", now - 200.0, "tool_use"),
                reply("b", now - 100.0, "tool_use")
            ),
        )
        .unwrap();
        let mut h =
            harness(json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false}}));
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.begin(
            vec![Root {
                provider: Provider::Claude,
                path: dir.join("projects"),
            }],
            now,
        );
        assert_eq!(h.service.store.records.len(), 2);
        // Rewritten shorter in place, then written on: read again from the start.
        std::fs::write(
            &log,
            format!("{prompt}{}", reply("a", now - 200.0, "tool_use")),
        )
        .unwrap();
        h.service.poll(now);
        use std::io::Write;
        std::fs::OpenOptions::new()
            .append(true)
            .open(&log)
            .unwrap()
            .write_all(reply("c", now - 1.0, "end_turn").as_bytes())
            .unwrap();
        h.service.poll(now);
        h.service.poll(now);
        assert_eq!(
            h.service.store.records.len(),
            3,
            "what was read stays counted"
        );
        assert!(
            h.events
                .lock()
                .unwrap()
                .iter()
                .any(|(n, e)| n == "agents://event" && e["kind"] == "finished")
        );
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_check_begun_before_a_redeem_does_not_bring_back_its_count() {
        let mut h = harness(json!({}));
        let summary = |n| codex::Summary {
            available: n,
            credits: vec![],
            limits: None,
            checked_at: 0.0,
        };
        h.service.resets.redeems = 1;
        h.service.finish(Job::Resets(Ok(summary(2)), 0), 0.0);
        assert!(h.service.resets.summary.is_none());
        h.service.finish(Job::Resets(Ok(summary(1)), 1), 0.0);
        assert_eq!(
            h.service.resets.summary.as_ref().map(|s| s.available),
            Some(1)
        );
    }

    #[test]
    fn settings_follow_the_prefs_and_keep_one_provider() {
        let s = settings(
            &json!({"island": {"agentsClaude": false, "agentsCodex": false, "agentsOpenCode": false, "agentsCopilot": false, "agentsGrok": false, "agentsLimitAlert": false, "agentsReadout": "limit", "agentsDailyBudget": 25, "agentsFinishMinimum": 99999}}),
        );
        assert!(s.enabled);
        assert_eq!(
            s.providers.len(),
            5,
            "the last provider can't be switched off"
        );
        assert_eq!(s.limit_threshold, None);
        assert!(s.limits_without_page, "the strip shows a limit");
        assert_eq!(s.daily_budget, Some(25.0));
        assert_eq!(s.finish_minimum, Some(3600.0));
        assert!(!settings(&json!({"island": {"sections": {"agents": false}}})).section);
        assert!(!settings(&json!({"island": {"hiddenModules": ["agents"]}})).section);
    }

    #[test]
    fn sessions_keep_reading_the_limits_with_the_ai_section_off() {
        let alone = settings(
            &json!({"island": {"sections": {"agents": false}, "agentsLimitAlert": false}}),
        );
        assert!(alone.enabled && !alone.section && alone.limits_only);
        assert_eq!(
            alone.providers,
            vec![Provider::Claude, Provider::Codex, Provider::Grok]
        );
        let no_grok =
            settings(&json!({"island": {"sections": {"agents": false}, "agentsGrok": false}}));
        assert_eq!(no_grok.providers, vec![Provider::Claude, Provider::Codex]);
        assert!(alone.limits_without_page, "Sessions shows them");
        assert!(
            !alone.checks_accounts(),
            "added Codex homes stay with the AI page"
        );
        let off = settings(
            &json!({"island": {"sections": {"agents": false}}, "sessions": {"limits": false}}),
        );
        assert!(!off.enabled, "with Sessions' limits off too, nothing reads");
        let hidden = settings(
            &json!({"island": {"sections": {"agents": false}, "hiddenModules": ["sessions"]}}),
        );
        assert!(!hidden.enabled, "nor with Sessions hidden");
        let both = settings(&json!({}));
        assert!(both.enabled && both.section && !both.limits_only);
        assert_eq!(both.providers.len(), 5);
        // The phone's /usage says which it is when it has nothing to show.
        assert!(reads_limits(&json!({})));
        assert!(reads_limits(
            &json!({"island": {"sections": {"agents": false}}})
        ));
        assert!(!reads_limits(
            &json!({"island": {"sections": {"agents": false}}, "sessions": {"limits": false}})
        ));
    }

    #[test]
    fn added_codex_homes_are_read_and_checked_only_while_their_cards_can_show() {
        let home = json!([{"id": "11111111-2222-4333-8444-555555555555", "name": "Work", "directory": r"C:\w"}]);
        let s = settings(&json!({"island": {"agentsCodexProfiles": home}}));
        assert_eq!(s.codex_profiles.len(), 1);
        assert!(s.checks_accounts());
        assert!(!settings(&json!({"island": {"agentsCodex": false}})).checks_accounts());
        assert!(!settings(&json!({"island": {"agentsHiddenCards": ["limits"]}})).checks_accounts());
        assert!(!settings(&json!({"island": {"sections": {"agents": false}}})).checks_accounts());
    }

    #[test]
    fn logs_become_a_snapshot_and_a_finished_turn_a_notice() {
        let dir = std::env::temp_dir().join(format!("openbar-service-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let projects = dir.join("projects").join("C--work-site");
        std::fs::create_dir_all(&projects).unwrap();
        let log = projects.join("sess-1.jsonl");
        let now = model::now();
        let iso = |t: Time| {
            chrono::DateTime::from_timestamp_millis((t * 1000.0) as i64)
                .unwrap()
                .to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
        };
        std::fs::write(&log, format!("{{\"type\":\"user\",\"sessionId\":\"sess-1\",\"cwd\":\"C:\\\\work\\\\site\",\"timestamp\":\"{}\",\"message\":{{\"content\":\"go\"}}}}\n", iso(now - 120.0))).unwrap();
        let mut h =
            harness(json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false}}));
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.begin(
            vec![Root {
                provider: Provider::Claude,
                path: dir.join("projects"),
            }],
            now,
        );
        let snapshot = h.service.state.snapshot.lock().unwrap().clone();
        assert_eq!(snapshot["loaded"], true);
        assert_eq!(
            snapshot["live"].as_array().unwrap().len(),
            1,
            "the open turn shows as working"
        );
        use std::io::Write;
        let reply = format!(
            "{{\"type\":\"assistant\",\"sessionId\":\"sess-1\",\"timestamp\":\"{}\",\"requestId\":\"r\",\"message\":{{\"id\":\"m\",\"model\":\"claude-opus-5-5\",\"stop_reason\":\"end_turn\",\"usage\":{{\"input_tokens\":100,\"output_tokens\":2000}}}}}}\n",
            iso(now - 1.0)
        );
        std::fs::OpenOptions::new()
            .append(true)
            .open(&log)
            .unwrap()
            .write_all(reply.as_bytes())
            .unwrap();
        h.service.poll(now);
        h.service.publish(now);
        let events = h.events.lock().unwrap().clone();
        let finished = events
            .iter()
            .find(|(n, _)| n == "agents://event")
            .expect("a notice");
        assert_eq!(finished.1["kind"], "finished");
        assert_eq!(finished.1["project"], "site");
        assert!(finished.1["duration"].as_f64().unwrap() >= 118.0);
        let last = &events
            .iter()
            .rev()
            .find(|(n, _)| n == "agents://snapshot")
            .unwrap()
            .1;
        assert!(last["live"].as_array().unwrap().is_empty());
        assert_eq!(last["periods"]["today"]["projects"][0]["name"], "site");
        assert!(last["periods"]["today"]["total"]["cost"].as_f64().unwrap() > 0.0);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_codex_logs_limits_and_plan_reach_the_snapshot() {
        let dir = std::env::temp_dir().join(format!("openbar-codex-limits-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let day = dir.join("sessions").join("2026").join("12").join("14");
        std::fs::create_dir_all(&day).unwrap();
        let now = model::now();
        let iso = |t: Time| {
            chrono::DateTime::from_timestamp_millis((t * 1000.0) as i64)
                .unwrap()
                .to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
        };
        let resets = (now + 3600.0) as i64;
        let lines = [
            format!(
                r#"{{"timestamp":"{}","type":"session_meta","payload":{{"id":"t1","cwd":"/code/api","source":"cli"}}}}"#,
                iso(now - 60.0)
            ),
            format!(
                r#"{{"timestamp":"{}","type":"turn_context","payload":{{"model":"gpt-5.6","cwd":"/code/api"}}}}"#,
                iso(now - 59.0)
            ),
            format!(
                r#"{{"timestamp":"{}","type":"event_msg","payload":{{"type":"token_count","info":{{"total_token_usage":{{"input_tokens":100,"cached_input_tokens":0,"output_tokens":36,"reasoning_output_tokens":0,"total_tokens":136}},"last_token_usage":{{"input_tokens":100,"cached_input_tokens":0,"output_tokens":36}}}},"rate_limits":{{"limit_id":"codex","primary":{{"used_percent":9.0,"window_minutes":300,"resets_at":{resets}}},"secondary":{{"used_percent":6.0,"window_minutes":10080,"resets_at":{resets}}},"plan_type":"plus"}}}}}}"#,
                iso(now - 58.0)
            ),
        ];
        std::fs::write(day.join("rollout-t1.jsonl"), lines.join("\n") + "\n").unwrap();
        let mut h =
            harness(json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false}}));
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.begin(
            vec![Root {
                provider: Provider::Codex,
                path: dir.join("sessions"),
            }],
            now,
        );
        let snapshot = h.service.state.snapshot.lock().unwrap().clone();
        let _ = std::fs::remove_dir_all(&dir);
        assert!(
            snapshot["limits"]["codex"]["windows"]
                .as_array()
                .is_some_and(|w| w.len() == 2),
            "the log's two windows: {}",
            snapshot["limits"]
        );
        assert_eq!(
            snapshot["plans"]["codex"]["name"], "Plus",
            "{}",
            snapshot["plans"]
        );
    }

    fn turn(started: Time, ended: Option<Time>, completed: bool) -> GrokTurn {
        GrokTurn {
            session: "grok:s".into(),
            project: "shop".into(),
            model: "grok-4.6".into(),
            started,
            ended,
            completed,
        }
    }

    #[test]
    fn grok_turns_from_sessions_are_live_and_say_when_they_finish() {
        let now = model::now();
        let mut h =
            harness(json!({"island": {"agentsPriceUpdates": false, "agentsFinishMinimum": 0}}));
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.running = Some(vec![Provider::Grok]);
        // One that had already ended when it was first told says nothing.
        h.service
            .follow_turns(vec![turn(now - 90.0, Some(now - 60.0), true)]);
        assert!(h.events.lock().unwrap().is_empty());
        h.service.follow_turns(vec![turn(now - 30.0, None, false)]);
        let live = serde_json::to_value(h.service.snapshot(now)).unwrap()["live"].clone();
        assert_eq!(live.as_array().unwrap().len(), 1);
        assert_eq!(live[0]["provider"], "grok");
        assert_eq!(live[0]["project"], "shop");
        h.service
            .follow_turns(vec![turn(now - 30.0, Some(now), true)]);
        let (name, event) = h.events.lock().unwrap().remove(0);
        assert_eq!(name, "agents://event");
        assert_eq!(
            (event["kind"].as_str(), event["provider"].as_str()),
            (Some("finished"), Some("grok"))
        );
        assert!((event["duration"].as_f64().unwrap() - 30.0).abs() < 0.01);
        assert!(
            serde_json::to_value(h.service.snapshot(now)).unwrap()["live"]
                .as_array()
                .unwrap()
                .is_empty()
        );
        // A turn that failed, or left with its session, finishes nothing.
        h.service.follow_turns(vec![turn(now, None, false)]);
        h.service
            .follow_turns(vec![turn(now, Some(now + 1.0), false)]);
        h.service.follow_turns(vec![turn(now + 2.0, None, false)]);
        h.service.follow_turns(vec![]);
        assert!(h.events.lock().unwrap().is_empty());
    }

    #[test]
    fn grok_waits_for_the_latest_spent_window_of_its_plan() {
        let now = 1_000.0;
        let mut h = harness(json!({"island": {"agentsPriceUpdates": false}}));
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.running = Some(vec![Provider::Grok]);
        assert_eq!(grok_plan(&h.service.state, now), None);
        let window = |used: f64, resets: Option<Time>| {
            LimitWindow::new(
                "grok.plan",
                model::WindowKind::Weekly,
                None,
                None,
                used,
                resets,
            )
        };
        let paid = |used: f64| LimitWindow::spending("grok.payg", used, 50.0, Some(9_000.0));
        let mut read = |windows: Vec<LimitWindow>, credit: Option<f64>| {
            let reading = grok_plan::Reading {
                windows,
                credit,
                plan: None,
                observed_at: now,
            };
            h.service.finish(Job::Grok(Ok(reading)), now);
            let (at, spent) = grok_plan(&h.service.state, now).unwrap();
            assert_eq!(at, now);
            spent
        };
        let spent = || vec![window(99.6, Some(2_000.0)), window(100.0, Some(3_000.0))];
        assert_eq!(read(spent(), None), Some(3_000.0));
        assert_eq!(read(vec![window(80.0, Some(5_000.0))], None), None);
        // One that renewed since, or never says when, holds nothing up.
        assert_eq!(read(vec![window(100.0, Some(500.0))], None), None);
        assert_eq!(read(vec![window(100.0, None)], None), None);
        // Grok goes on with credit, or as pay as you go up to its limit.
        assert_eq!(read(spent(), Some(12.5)), None);
        let with = |used: f64| spent().into_iter().chain(paid(used)).collect::<Vec<_>>();
        assert_eq!(read(with(3.55), None), None);
        assert_eq!(read(with(50.0), None), Some(3_000.0));
        assert_eq!(read(with(50.0), Some(0.0)), Some(3_000.0));
    }

    #[test]
    fn read_for_sessions_alone_only_limits_leave() {
        let dir = std::env::temp_dir().join(format!("openbar-limits-only-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let projects = dir.join("projects").join("C--work-site");
        std::fs::create_dir_all(&projects).unwrap();
        let now = model::now();
        let iso = |t: Time| {
            chrono::DateTime::from_timestamp_millis((t * 1000.0) as i64)
                .unwrap()
                .to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
        };
        std::fs::write(
            projects.join("sess-1.jsonl"),
            format!(
                "{{\"type\":\"user\",\"sessionId\":\"sess-1\",\"cwd\":\"C:\\\\work\\\\site\",\"timestamp\":\"{}\",\"message\":{{\"content\":\"go\"}}}}\n{{\"type\":\"assistant\",\"sessionId\":\"sess-1\",\"timestamp\":\"{}\",\"requestId\":\"r\",\"message\":{{\"id\":\"m\",\"model\":\"claude-opus-5-5\",\"stop_reason\":\"end_turn\",\"usage\":{{\"input_tokens\":100,\"output_tokens\":2000}}}}}}\n",
                iso(now - 120.0),
                iso(now - 100.0)
            ),
        )
        .unwrap();
        let mut h = harness(
            json!({"island": {"sections": {"agents": false}, "agentsPriceUpdates": false, "agentsFinishMinimum": 0}}),
        );
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.begin(
            vec![Root {
                provider: Provider::Claude,
                path: dir.join("projects"),
            }],
            now,
        );
        let snapshot = h.service.state.snapshot.lock().unwrap().clone();
        assert_eq!(snapshot["loaded"], true);
        assert!(
            snapshot["live"].as_array().unwrap().is_empty(),
            "no turn at work leaves"
        );
        assert_eq!(
            snapshot["periods"]["today"]["total"]["cost"]
                .as_f64()
                .unwrap_or(0.0),
            0.0,
            "nor any spend"
        );
        h.service.report(Event::Finished {
            provider: Provider::Claude,
            duration: 120.0,
            cost: 1.0,
            tokens: 10,
            project: "site".into(),
        });
        h.service.report(Event::BudgetReached {
            spent: 9.0,
            budget: 1.0,
        });
        assert!(
            !h.events
                .lock()
                .unwrap()
                .iter()
                .any(|(n, _)| n == "agents://event"),
            "only limit alerts are told"
        );
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn grok_plan_limit_and_name_reach_the_snapshot_until_it_signs_out() {
        let now = model::now();
        let mut h =
            harness(json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false}}));
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.begin(vec![], now);
        let answer = json!({"config": {"creditUsagePercent": 42, "currentPeriod": {"type": "USAGE_PERIOD_TYPE_WEEKLY", "end": "2099-12-21T00:00:00Z"}}, "subscription_tier": "SuperGrok"});
        h.service
            .finish(Job::Grok(grok_plan::reading(&answer, now)), now);
        h.service.publish(now);
        let snapshot = h.service.state.snapshot.lock().unwrap().clone();
        assert_eq!(
            snapshot["limits"]["grok"]["windows"][0]["usedPercent"],
            42.0
        );
        assert_eq!(snapshot["limits"]["grok"]["windows"][0]["kind"], "weekly");
        assert_eq!(snapshot["plans"]["grok"]["name"], "SuperGrok");
        // One that did not answer keeps the reading.
        h.service
            .finish(Job::Grok(Err(grok_plan::Failure::Unreachable)), now);
        h.service.publish(now);
        let kept = h.service.state.snapshot.lock().unwrap().clone();
        assert_eq!(kept["limits"]["grok"]["windows"][0]["usedPercent"], 42.0);
        assert_eq!(h.service.grok.streak, 1);
        h.service
            .finish(Job::Grok(Err(grok_plan::Failure::NeedsSignIn)), now);
        h.service.publish(now);
        let gone = h.service.state.snapshot.lock().unwrap().clone();
        assert!(gone["limits"].get("grok").is_none(), "{}", gone["limits"]);
        assert!(gone["plans"].get("grok").is_none());
        assert_eq!(h.service.grok.streak, 0);
    }

    /// A service with Grok on and a management key added, and the reading a
    /// team's check brings.
    fn with_team(prefs: Value, now: Time) -> (Harness, xai_team::Reading) {
        let mut h = harness(prefs);
        h.service.settings = Some(settings(&(h.service.prefs)()));
        h.service.begin(vec![], now);
        let invoice = json!({
            "coreInvoice": {"amountBeforeVat": "8500", "prepaidCreditsUsed": {"val": "-1216"}},
            "effectiveSpendingLimit": "10000",
            "billingCycle": {"year": 2099, "month": 11},
        });
        let balance = json!({"total": {"val": "-4500"}});
        let reading = xai_team::reading(&balance, Some(&invoice), now).unwrap();
        (h, reading)
    }

    fn published(h: &mut Harness, now: Time) -> Value {
        h.service.publish(now);
        h.service.state.snapshot.lock().unwrap().clone()
    }

    #[test]
    fn a_grok_plans_credit_and_an_api_teams_stand_beside_each_other() {
        let now = model::now();
        let (mut h, reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false, "agentsGrokTeam": true}}),
            now,
        );
        let answer = json!({"config": {
            "creditUsagePercent": 42, "currentPeriod": {"type": "USAGE_PERIOD_TYPE_WEEKLY", "end": "2099-12-21T00:00:00Z"},
            "prepaidBalance": {"val": -1000}, "onDemandCap": {"val": 5000}, "onDemandUsed": {"val": 355},
        }});
        h.service
            .finish(Job::Grok(grok_plan::reading(&answer, now)), now);
        h.service.team.checking = true;
        h.service
            .finish(Job::Team(Ok(reading.clone()), h.service.team.turn), now);
        let s = published(&mut h, now);
        let ids: Vec<&str> = s["limits"]["grok"]["windows"]
            .as_array()
            .unwrap()
            .iter()
            .map(|w| w["id"].as_str().unwrap())
            .collect();
        assert_eq!(ids, ["grok.weekly", "grok.payg", "grok.spending"]);
        let spending = &s["limits"]["grok"]["windows"][2];
        assert_eq!(spending["spend"], json!({"used": 85.0, "limit": 100.0}));
        assert!(
            s["limits"]["grok"]["windows"][0].get("spend").is_none(),
            "a share of a plan is no money"
        );
        assert_eq!(
            s["balances"],
            json!([
                {"id": "grok.plan", "provider": "grok", "amount": 10.0, "estimated": false},
                {"id": "grok.team", "provider": "grok", "amount": 32.84, "estimated": false},
            ])
        );
        assert_eq!(s["grok"]["failure"], Value::Null);
        assert_eq!(s["grok"]["team"]["added"], true);
        assert_eq!(s["grok"]["team"]["checking"], false);
        // Signed out of Grok CLI: its plan goes, the API team stays.
        h.service
            .finish(Job::Grok(Err(grok_plan::Failure::NeedsSignIn)), now);
        let s = published(&mut h, now);
        assert_eq!(s["limits"]["grok"]["windows"][0]["id"], "grok.spending");
        assert_eq!(s["balances"].as_array().unwrap().len(), 1);
        assert_eq!(s["grok"]["failure"], "needsSignIn");
        assert_eq!(s["grok"]["checkedAt"], Value::Null);
        // xAI that did not answer keeps the reading; a refused key drops it.
        let turn = h.service.team.turn;
        h.service.finish(
            Job::Team(Err(xai_team::Failure::Unreachable), turn),
            now + 60.0,
        );
        assert_eq!(h.service.team.streak, 1);
        let s = published(&mut h, now + 60.0);
        assert_eq!(s["balances"][0]["amount"], 32.84);
        assert_eq!(s["grok"]["team"]["failure"], "unreachable");
        h.service
            .finish(Job::Team(Err(xai_team::Failure::InvalidKey), turn), now);
        let s = published(&mut h, now);
        assert!(s["limits"].get("grok").is_none());
        assert!(s["balances"].as_array().unwrap().is_empty());
        assert_eq!(s["grok"]["team"]["failure"], "invalidKey");
        assert!(
            s["seen"].as_array().unwrap().contains(&json!("grok")),
            "a key that stopped working still has a card to say so"
        );
    }

    #[test]
    fn a_team_reading_older_than_a_day_goes_when_xai_stays_silent() {
        let now = model::now();
        let (mut h, reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false, "agentsGrokTeam": true}}),
            now,
        );
        let turn = h.service.team.turn;
        h.service.finish(Job::Team(Ok(reading), turn), now);
        let later = now + DAY;
        h.service
            .finish(Job::Team(Err(xai_team::Failure::Unreachable), turn), later);
        assert!(
            published(&mut h, later)["balances"]
                .as_array()
                .unwrap()
                .is_empty()
        );
    }

    #[test]
    fn the_answer_to_a_replaced_or_removed_key_is_set_aside() {
        let now = model::now();
        let (mut h, reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false, "agentsGrokTeam": true}}),
            now,
        );
        let on = h.service.settings.clone().unwrap();
        let old = h.service.team.turn;
        h.service.schedule_team(
            &on,
            false,
            false,
            Some(TeamChange::Added("new".into(), reading.clone())),
            now,
        );
        assert_eq!(h.service.team.key.as_deref(), Some("new"));
        h.service
            .finish(Job::Team(Err(xai_team::Failure::InvalidKey), old), now);
        h.service.finish(Job::TeamKey(Ok(None), old), now);
        let s = published(&mut h, now);
        assert_eq!(s["balances"][0]["amount"], 32.84);
        assert_eq!(s["grok"]["team"]["failure"], Value::Null);
        // Removed: its reading goes, and so would a late answer's.
        let before = h.service.team.turn;
        h.service
            .schedule_team(&on, false, false, Some(TeamChange::Removed), now);
        h.service.finish(Job::Team(Ok(reading), before), now);
        let s = published(&mut h, now);
        assert!(s["balances"].as_array().unwrap().is_empty());
        assert!(s["limits"].get("grok").is_none());
        assert_eq!(h.service.team.key, None);
    }

    #[test]
    fn no_team_is_asked_about_without_a_key_grok_and_the_section() {
        let team = |prefs: Value| settings(&prefs).checks_team();
        assert!(!team(json!({})), "off until a key is added");
        assert!(team(json!({"island": {"agentsGrokTeam": true}})));
        assert!(!team(
            json!({"island": {"agentsGrokTeam": true, "agentsGrok": false}})
        ));
        assert!(!team(
            json!({"island": {"agentsGrokTeam": true, "sections": {"agents": false}}})
        ));
        assert!(!team(
            json!({"island": {"agentsGrokTeam": true, "enabled": false}})
        ));
        // Turning Grok off drops what is held of the team.
        let now = model::now();
        let (mut h, reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false, "agentsGrokTeam": true}}),
            now,
        );
        h.service.team.key = Some("k".into());
        h.service
            .finish(Job::Team(Ok(reading), h.service.team.turn), now);
        let off = settings(&json!({"island": {"agentsGrok": false, "agentsGrokTeam": true}}));
        h.service.schedule_team(&off, true, true, None, now);
        assert_eq!(h.service.team.key, None);
        assert!(!h.service.team.checking);
        assert!(!h.service.store.limits.contains_key(&Provider::Grok));
    }

    #[test]
    fn a_key_gone_from_the_store_is_said_and_looked_for_again_when_asked() {
        let now = model::now();
        let (mut h, _) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false, "agentsGrokTeam": true}}),
            now,
        );
        let turn = h.service.team.turn;
        h.service.finish(Job::TeamKey(Ok(None), turn), now);
        assert_eq!(published(&mut h, now)["grok"]["team"]["failure"], "noKey");
        h.service
            .finish(Job::TeamKey(Ok(Some("k".into())), turn), now);
        assert_eq!(h.service.team.key.as_deref(), Some("k"));
        assert_eq!(h.service.team.failure, None);
        assert!(h.service.team.attempted < 0.0, "asked about at once");
    }

    #[test]
    fn check_now_reads_the_key_and_then_asks_the_team() {
        let now = model::now();
        let (mut h, _) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsLimitAlert": false, "agentsGrokTeam": true}}),
            now,
        );
        let turn = h.service.team.turn;
        // Nothing uses it: no page, no alert, nobody asks.
        assert_eq!(h.service.team_step(false, false, false, now), None);
        assert_eq!(
            h.service.team_step(false, false, true, now),
            Some(TeamStep::ReadKey { ask: true })
        );
        assert_eq!(h.service.team_step(false, false, true, now), None);
        h.service.dirty = false;
        h.service
            .finish(Job::TeamKey(Ok(Some("k".into())), turn), now);
        assert!(h.service.dirty, "Settings hears of it");
        assert_eq!(
            h.service.team_step(false, false, false, now),
            Some(TeamStep::Check("k".into())),
            "carried on though nobody asks again"
        );
        h.service
            .finish(Job::Team(Err(xai_team::Failure::Refused), turn), now);
        assert_eq!(h.service.team_step(false, false, false, now + DAY), None);
    }

    #[test]
    fn a_locked_store_is_looked_at_again_without_asking_the_person() {
        let now = model::now();
        let (mut h, _) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsGrokTeam": true}}),
            now,
        );
        let turn = h.service.team.turn;
        assert_eq!(
            h.service.team_step(true, true, false, now),
            Some(TeamStep::ReadKey { ask: true }),
            "the first time it may"
        );
        h.service
            .finish(Job::TeamKey(Err(xai_team::Failure::Locked), turn), now);
        let s = published(&mut h, now);
        assert_eq!(s["grok"]["team"]["failure"], "locked");
        assert_eq!(s["grok"]["team"]["added"], true);
        assert_eq!(h.service.team_step(true, true, false, now + 60.0), None);
        assert_eq!(
            h.service.team_step(true, true, false, now + 301.0),
            Some(TeamStep::ReadKey { ask: false })
        );
        // Check now while it is looked at quietly asks once that is done.
        assert_eq!(h.service.team_step(true, true, true, now + 301.0), None);
        h.service.finish(
            Job::TeamKey(Err(xai_team::Failure::Locked), turn),
            now + 301.0,
        );
        assert_eq!(
            h.service.team_step(true, true, true, now + 302.0),
            Some(TeamStep::ReadKey { ask: true })
        );
    }

    /// The limits the archive kept, as they stand before anyone answers.
    fn with_saved(now: Time) -> (Harness, xai_team::Reading) {
        let (mut h, reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsGrokTeam": true}}),
            now,
        );
        h.service.store.set_limits(Limits {
            provider: Provider::Grok,
            windows: vec![
                LimitWindow::new(
                    "grok.weekly",
                    model::WindowKind::Weekly,
                    None,
                    None,
                    90.0,
                    Some(now.floor() + 3.0 * DAY),
                ),
                reading.spending.clone().unwrap(),
            ],
            observed_at: now - 3_600.0,
            source: model::LimitSource::Account,
        });
        h.service.keep_saved_grok(now);
        h.service.previous_limits = h.service.store.limits.clone();
        h.events.lock().unwrap().clear();
        (h, reading)
    }

    fn grok_windows(h: &mut Harness, now: Time) -> Vec<(String, f64)> {
        published(h, now)["limits"]["grok"]["windows"]
            .as_array()
            .map(|all| {
                all.iter()
                    .map(|w| {
                        (
                            w["id"].as_str().unwrap().to_owned(),
                            w["usedPercent"].as_f64().unwrap(),
                        )
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    #[test]
    fn saved_grok_limits_stand_until_each_source_answers() {
        let now = model::now();
        let plan = || {
            let end = chrono::DateTime::from_timestamp((now.floor() + 3.0 * DAY) as i64, 0);
            let answer = json!({"config": {"creditUsagePercent": 91,
                "currentPeriod": {"type": "USAGE_PERIOD_TYPE_WEEKLY", "end": end.unwrap().to_rfc3339()}}});
            Job::Grok(grok_plan::reading(&answer, now))
        };
        let ids = |windows: Vec<(String, f64)>| -> Vec<String> {
            windows.into_iter().map(|w| w.0).collect()
        };
        let (mut h, _) = with_saved(now);
        let both = ids(grok_windows(&mut h, now));
        assert_eq!(both.len(), 2);
        // Neither can be reached: both stay.
        let turn = h.service.team.turn;
        h.service
            .finish(Job::Grok(Err(grok_plan::Failure::Unreachable)), now);
        h.service
            .finish(Job::Team(Err(xai_team::Failure::Unreachable), turn), now);
        assert_eq!(ids(grok_windows(&mut h, now)), both);
        // Whichever answers first, the other's stays, and nothing warns again.
        for team_first in [false, true] {
            let (mut h, reading) = with_saved(now);
            let turn = h.service.team.turn;
            let team = Job::Team(Ok(reading), turn);
            let (first, second) = if team_first {
                (team, plan())
            } else {
                (plan(), team)
            };
            h.service.finish(first, now);
            assert_eq!(grok_windows(&mut h, now).len(), 2, "{team_first}");
            h.service.finish(second, now);
            let shown = grok_windows(&mut h, now);
            assert_eq!(shown.len(), 2);
            assert_eq!(shown[0].1, 91.0);
            let events = h.events.lock().unwrap();
            assert!(
                !events.iter().any(|(name, _)| name == "agents://event"),
                "{events:?}"
            );
        }
        // Signed out, and a key no longer there: theirs go.
        let (mut h, _) = with_saved(now);
        let turn = h.service.team.turn;
        h.service
            .finish(Job::Grok(Err(grok_plan::Failure::NeedsSignIn)), now);
        assert_eq!(ids(grok_windows(&mut h, now)), [xai_team::SPENDING]);
        h.service.finish(Job::TeamKey(Ok(None), turn), now);
        assert!(grok_windows(&mut h, now).is_empty());
    }

    #[test]
    fn the_plan_says_how_old_groks_limits_are() {
        let now = model::now();
        let (mut h, mut reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsGrokTeam": true}}),
            now,
        );
        reading.observed_at = now - 1_700.0;
        let turn = h.service.team.turn;
        h.service.finish(Job::Team(Ok(reading), turn), now);
        let answer = json!({"config": {"creditUsagePercent": 42,
            "currentPeriod": {"type": "USAGE_PERIOD_TYPE_WEEKLY", "end": "2099-12-21T00:00:00Z"}}});
        h.service
            .finish(Job::Grok(grok_plan::reading(&answer, now)), now);
        assert_eq!(h.service.store.limits[&Provider::Grok].observed_at, now);
    }

    #[test]
    fn a_raised_spending_limit_renews_nothing() {
        let now = model::now();
        let (mut h, reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsGrokTeam": true}}),
            now,
        );
        let turn = h.service.team.turn;
        let of = |used: f64, limit: f64| {
            let mut reading = reading.clone();
            reading.spending = LimitWindow::spending(xai_team::SPENDING, used, limit, None);
            Job::Team(Ok(reading), turn)
        };
        let kinds = |h: &Harness| -> Vec<String> {
            let events = h.events.lock().unwrap();
            let told = events.iter().filter(|(name, _)| name == "agents://event");
            told.map(|(_, e)| e["kind"].as_str().unwrap().to_owned())
                .collect()
        };
        h.service.finish(of(20.0, 100.0), now);
        h.service.finish(of(85.0, 100.0), now);
        assert_eq!(kinds(&h), ["limitWarning"]);
        h.service.finish(of(85.0, 200.0), now);
        assert_eq!(kinds(&h), ["limitWarning"], "only its limit was raised");
        h.service.finish(of(2.0, 200.0), now);
        assert_eq!(kinds(&h), ["limitWarning", "limitReset"]);
    }

    #[test]
    fn a_team_near_its_spending_limit_warns_once() {
        let now = model::now();
        let (mut h, reading) = with_team(
            json!({"island": {"agentsPriceUpdates": false, "agentsGrokTeam": true}}),
            now,
        );
        let turn = h.service.team.turn;
        let mut low = reading.clone();
        low.spending = LimitWindow::spending(xai_team::SPENDING, 20.0, 100.0, None);
        h.service.finish(Job::Team(Ok(low), turn), now);
        h.service.finish(Job::Team(Ok(reading.clone()), turn), now);
        h.service.finish(Job::Team(Ok(reading), turn), now);
        let events = h.events.lock().unwrap();
        let warnings: Vec<&Value> = events
            .iter()
            .filter(|(name, _)| name == "agents://event")
            .map(|(_, payload)| payload)
            .collect();
        assert_eq!(warnings.len(), 1, "{warnings:?}");
        assert_eq!(warnings[0]["kind"], "limitWarning");
        assert_eq!(warnings[0]["window"]["spend"]["used"], 85.0);
    }

    #[test]
    fn sessions_alone_read_no_grok_session_for_its_limit() {
        let dir = std::env::temp_dir().join(format!("openbar-grok-alone-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let mut h = harness(
            json!({"island": {"sections": {"agents": false}, "agentsPriceUpdates": false, "agentsLimitAlert": false}}),
        );
        h.service.settings = Some(settings(&(h.service.prefs)()));
        assert!(h.service.settings.as_ref().unwrap().limits_only);
        h.service.begin(
            vec![Root {
                provider: Provider::Grok,
                path: dir.clone(),
            }],
            model::now(),
        );
        assert!(h.service.on(Provider::Grok), "its limit is still asked for");
        assert!(h.service.roots.is_empty(), "but no session of it is read");
        // The same three agents with the AI section on: Grok's sessions are
        // read again, so reading starts over, and the other way round.
        let full = settings(&json!({"island": {"agentsOpenCode": false, "agentsCopilot": false}}));
        assert_eq!(Some(&full.providers), h.service.running.as_ref());
        assert!(h.service.starts_over(&full));
        assert!(!h.service.starts_over(h.service.settings.as_ref().unwrap()));
        let no_grok =
            settings(&json!({"island": {"sections": {"agents": false}, "agentsGrok": false}}));
        h.service.settings = Some(no_grok.clone());
        h.service.begin(vec![], model::now());
        let without = settings(
            &json!({"island": {"agentsOpenCode": false, "agentsCopilot": false, "agentsGrok": false}}),
        );
        assert!(
            !h.service.starts_over(&without),
            "without Grok the mode alone changes nothing read"
        );
    }
}
