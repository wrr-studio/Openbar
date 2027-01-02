// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Gemini CLI, Copilot CLI, Cursor, OpenCode, Pi, Mistral Vibe, Devin CLI,
//! Google Antigravity and Grok CLI in the Sessions list (AgentHookMessage.swift, AgentHookSessions.swift,
//! AgentHookInstaller.swift, AgentHookSupport.swift).
//! The hook the island installs is this app run with `--hook --agent <name>
//! --event <hook>`, which wraps what the agent hands it in an envelope:
//!
//! `{"openbar": "gemini", "hook": "BeforeTool", "pid": 0, "event": {…}}`
//!
//! OpenCode's plugin and Pi's extension write the same envelope with an
//! event of their own making. None of these agents keeps a registry, so a session is listed from
//! its first event until it ends, its process quits, or (for Cursor's app and
//! Antigravity's language server, whose process outlives its conversations)
//! it has been quiet a while.

use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};

use serde_json::{Map, Value, json};

use super::file_diff;
use super::models::{
    ChatMessage, ChatRole, ContentPolicy, HostKind, LimitStop, Permission, Provider, Question,
    QuestionOption, Session, SessionEvent, SessionPhase, TaskProgress, Time, Tokens, ToolUse,
    project_name, str_of, tool_summary,
};
use super::transcript::REPLY_LIMIT;

/// The envelope's key, which no agent's own payload carries.
pub const KEY: &str = "openbar";
/// How long after a Grok turn ended on a rate limit its plan's reading may
/// still say that the plan was why: a few checks' time.
const GROK_LIMIT_LOOKUP: Time = 900.0;
/// How long the end of such a turn waits for that reading before it is told.
const GROK_LIMIT_HOLD: Time = 20.0;
pub const ANSWER_IN_TERMINAL: &str = super::codex::state::ANSWER_IN_TERMINAL;
/// How long an unread finished turn stays marked, as for Claude Code.
pub const FINISHED_FOR: Time = 10.0 * 60.0;
/// A Cursor or Antigravity conversation nothing was heard from for this long
/// leaves the list.
pub const QUIET_FOR: Time = 30.0 * 60.0;
const TIMELINE_LENGTH: usize = 12;
const CHAT_LENGTH: usize = 40;

impl Provider {
    pub const HOOK_AGENTS: [Provider; 30] = [
        Provider::Gemini,
        Provider::Copilot,
        Provider::Opencode,
        Provider::Cursor,
        Provider::Pi,
        Provider::Vibe,
        Provider::Devin,
        Provider::Antigravity,
        Provider::Grok,
        Provider::Zcode,
        Provider::Hermes,
        Provider::Qwen,
        Provider::Droid,
        Provider::Cline,
        Provider::Kimi,
        Provider::Kiro,
        Provider::Openclaw,
        Provider::Goose,
        Provider::Aider,
        Provider::Amp,
        Provider::Deepseek,
        Provider::Codebuddy,
        Provider::Commandcode,
        Provider::Minimax,
        Provider::Mimo,
        Provider::Ohmypi,
        Provider::Qoder,
        Provider::Kilo,
        Provider::Trae,
        Provider::Traecli,
    ];

    /// The hook agents the island puts hooks or a plugin into. Cline and
    /// Goose are read from their own session stores instead, and Aider from
    /// its process, terminal and chat history: they get nothing (#241, #313,
    /// #314).
    pub const INSTALLED_AGENTS: [Provider; 27] = [
        Provider::Gemini,
        Provider::Copilot,
        Provider::Opencode,
        Provider::Cursor,
        Provider::Pi,
        Provider::Vibe,
        Provider::Devin,
        Provider::Antigravity,
        Provider::Grok,
        Provider::Zcode,
        Provider::Hermes,
        Provider::Qwen,
        Provider::Droid,
        Provider::Kimi,
        Provider::Kiro,
        Provider::Openclaw,
        Provider::Amp,
        Provider::Deepseek,
        Provider::Codebuddy,
        Provider::Commandcode,
        Provider::Minimax,
        Provider::Mimo,
        Provider::Ohmypi,
        Provider::Qoder,
        Provider::Kilo,
        Provider::Trae,
        Provider::Traecli,
    ];

    /// Whether the island puts hooks or a plugin into the agent.
    pub fn installs_hooks(self) -> bool {
        Self::INSTALLED_AGENTS.contains(&self)
    }

    pub fn reports_through_hooks(self) -> bool {
        Self::HOOK_AGENTS.contains(&self)
    }

    /// Gemini CLI's hook can't approve a call past its own prompt (its
    /// `allow` still goes on to its own check), and Copilot CLI's runs before
    /// its own rules, so holding it would ask about calls Copilot runs by
    /// itself; the island answers the dialog they open with its keys instead,
    /// where the terminal takes them, from releases whose dialog was checked
    /// (terminal_approvals.rs, #417); older ones are answered in the agent. Mistral Vibe's hooks only hear of a prompt, Cursor keeps
    /// its approvals, Pi asks none of its own, Devin CLI's stay in Devin and
    /// Google Antigravity's hook can approve only by holding every tool call,
    /// since it isn't told which ones Antigravity would ask about;
    /// the person answers those in the agent. Grok CLI's hooks can't approve
    /// either, but its prompt takes Return for yes and Ctrl-C for no, which
    /// the island presses in its terminal where it can (#243). ZCode's
    /// permission hook answers like Claude Code's, racing its own prompt:
    /// whichever answers first wins (#245). Hermes's hooks only hear of a
    /// dangerous command; its classic prompt takes Return for the Allow once
    /// it has picked and arrows down to Deny (#244). Qwen Code's permission
    /// hook holds its request until the island answers; its questions and
    /// plans take keys in its terminal (#239). Factory Droid's prompts take
    /// Return for yes, arrows down to its no, and numbers for its questions
    /// and specs (#242). Cline's CLI takes Return and `n`, and a question's
    /// number, and a session its hub runs is answered there too; its
    /// extension asks only in its own panel (#241). Kimi Code's hooks only
    /// tell of a request: its terminal UI takes a choice's number, and its
    /// local server the answer itself (#240). OpenClaw's plugin answers its
    /// gateway's approvals as an approval client of it (#316). Goose's CLI
    /// dialog takes Return and arrow keys (#313). Aider's questions take
    /// their letter and Return, where the island reads its terminal's screen
    /// (#314). Amp asks nothing by default; what its own rules or plugins ask
    /// is shown as a wait and answered in Amp, which plugins can't answer (#312).
    /// DeepSeek Harness's plugin answers its approvals and questions inside
    /// it, whichever of the island and the Web UI answers first (#321).
    /// CodeBuddy Code's permission hook holds its request until the island
    /// answers; its questions and plans take keys in its terminal (#319).
    /// Command Code's mod holds its approvals and questions until the island
    /// answers; a plan and its safety questions are answered in its dialog (#324).
    /// MiniMax Code CLI's holds its request for a few seconds; after that, and
    /// for its questions and plans, its dialog takes keys (#320).
    /// MiMo Code's plugin answers its permissions and questions inside it,
    /// whichever of the island and MiMo answers first (#322).
    /// Qoder's permission hook answers like ZCode's, racing its own dialog,
    /// for its tools, questions and plans alike (#318). Kilo Code's plugin
    /// answers its permissions, questions and plans inside it, whichever of
    /// the island and Kilo answers first (#315).
    /// TRAE CLI's permission hook holds its request until the island answers;
    /// its questions and plans are answered in its terminal. The TRAE IDE asks
    /// only in its own window (#317).
    pub fn answers_permissions(self) -> bool {
        matches!(
            self,
            Provider::Claude
                | Provider::Codex
                | Provider::Gemini
                | Provider::Copilot
                | Provider::Opencode
                | Provider::Grok
                | Provider::Zcode
                | Provider::Hermes
                | Provider::Qwen
                | Provider::Droid
                | Provider::Cline
                | Provider::Kimi
                | Provider::Kiro
                | Provider::Openclaw
                | Provider::Goose
                | Provider::Aider
                | Provider::Deepseek
                | Provider::Codebuddy
                | Provider::Commandcode
                | Provider::Minimax
                | Provider::Mimo
                | Provider::Ohmypi
                | Provider::Qoder
                | Provider::Kilo
                | Provider::Traecli
        )
    }

    pub fn key(self) -> &'static str {
        match self {
            Provider::Claude => "claude",
            Provider::Codex => "codex",
            Provider::Gemini => "gemini",
            Provider::Copilot => "copilot",
            Provider::Opencode => "opencode",
            Provider::Cursor => "cursor",
            Provider::Pi => "pi",
            Provider::Vibe => "vibe",
            Provider::Devin => "devin",
            Provider::Antigravity => "antigravity",
            Provider::Grok => "grok",
            Provider::Zcode => "zcode",
            Provider::Hermes => "hermes",
            Provider::Qwen => "qwen",
            Provider::Droid => "droid",
            Provider::Cline => "cline",
            Provider::Kimi => "kimi",
            Provider::Kiro => "kiro",
            Provider::Openclaw => "openclaw",
            Provider::Goose => "goose",
            Provider::Aider => "aider",
            Provider::Amp => "amp",
            Provider::Deepseek => "deepseek",
            Provider::Codebuddy => "codebuddy",
            Provider::Commandcode => "commandcode",
            Provider::Minimax => "minimax",
            Provider::Mimo => "mimo",
            Provider::Ohmypi => "ohmypi",
            Provider::Qoder => "qoder",
            Provider::Kilo => "kilo",
            Provider::Trae => "trae",
            Provider::Traecli => "traecli",
            Provider::Custom => "custom",
        }
    }

    /// Whether the agent's own plugin or extension, running inside it, tells
    /// the island of its sessions and takes replies back.
    pub fn reports_through_plugin(self) -> bool {
        matches!(
            self,
            Provider::Opencode
                | Provider::Pi
                | Provider::Openclaw
                | Provider::Amp
                | Provider::Deepseek
                | Provider::Commandcode
                | Provider::Mimo
                | Provider::Ohmypi
                | Provider::Kilo
        )
    }

    /// Whether the plugin holds a permission request open until the island
    /// answers it: OpenCode's, OpenClaw's for its gateway's approvals, and
    /// DeepSeek Harness's, Command Code's, MiMo Code's, Oh My Pi's and Kilo
    /// Code's for their approvals and questions (#321, #322, #324, #323, #315).
    pub fn plugin_waits_for_answers(self) -> bool {
        matches!(
            self,
            Provider::Opencode
                | Provider::Openclaw
                | Provider::Deepseek
                | Provider::Commandcode
                | Provider::Mimo
                | Provider::Ohmypi
                | Provider::Kilo
        )
    }

    /// Whether the plugin holds the agent's questions open too, until the
    /// island or the agent answers: DeepSeek Harness's, Command Code's, MiMo Code's,
    /// Oh My Pi's and Kilo Code's.
    pub fn plugin_asks_questions(self) -> bool {
        matches!(
            self,
            Provider::Deepseek
                | Provider::Commandcode
                | Provider::Mimo
                | Provider::Ohmypi
                | Provider::Kilo
        )
    }

    pub fn from_key(key: &str) -> Option<Provider> {
        [
            Provider::Claude,
            Provider::Codex,
            Provider::Gemini,
            Provider::Copilot,
            Provider::Opencode,
            Provider::Cursor,
            Provider::Pi,
            Provider::Vibe,
            Provider::Devin,
            Provider::Antigravity,
            Provider::Grok,
            Provider::Zcode,
            Provider::Hermes,
            Provider::Qwen,
            Provider::Droid,
            Provider::Cline,
            Provider::Kimi,
            Provider::Kiro,
            Provider::Openclaw,
            Provider::Goose,
            Provider::Aider,
            Provider::Amp,
            Provider::Deepseek,
            Provider::Codebuddy,
            Provider::Commandcode,
            Provider::Minimax,
            Provider::Mimo,
            Provider::Ohmypi,
            Provider::Qoder,
            Provider::Kilo,
            Provider::Trae,
            Provider::Traecli,
            Provider::Custom,
        ]
        .into_iter()
        .find(|p| p.key() == key)
    }
}

// MARK: Events

#[derive(Clone, Debug, PartialEq)]
pub enum Kind {
    Started,
    Ended,
    /// The person sent a prompt and a turn began; its text with previews.
    Prompt(Option<String>),
    /// The agent is at work, as OpenCode's busy status or Cursor's thoughts say.
    Working,
    ToolStarted(ToolUse),
    /// Tools the agent gives no id are matched by name and input.
    ToolFinished {
        id: Option<String>,
        name: String,
        input_key: Option<u64>,
        failed: bool,
        started: Option<Time>,
    },
    Permission(Permission),
    /// A permission or question the island answers itself, over the
    /// connection that holds it (Vibe's app-server proxy).
    HeldPermission(Permission),
    PermissionSettled(Option<String>),
    Question,
    Reply(String),
    Stopped {
        last_text: Option<String>,
        failed: bool,
    },
    /// The turn that just stopped ended on an error, not on the person
    /// (Grok CLI's `StopFailure`); `rate_limited` when a limit was why.
    Failed {
        rate_limited: bool,
    },
    Model(String),
    /// What a permission would ask of the tool about to run, kept until the
    /// agent tells it asks (Grok CLI names the tool only before).
    MayAsk(Permission),
    Title(String),
    Usage {
        key: String,
        tokens: Tokens,
        cost: f64,
    },
    /// Where the person sees the session: Hermes's classic terminal UI
    /// (`cli`), its Ink UI (`tui`) or its app (`desktop`).
    Client(String),
    /// Whether the session runs in its agent's no-ask mode (Grok CLI's
    /// always-approve, #602).
    NoAsk(bool),
    /// How hard the model thinks, as its session keeps it (Grok CLI).
    Effort(String),
    /// The agent's to-do list as it stands now (Grok CLI).
    Tasks(TaskProgress),
}

#[derive(Clone, Debug, PartialEq)]
pub struct AgentEvent {
    pub provider: Provider,
    pub session_id: String,
    pub pid: i32,
    pub cwd: Option<String>,
    pub date: Time,
    pub kind: Kind,
}

impl AgentEvent {
    pub fn id(&self) -> String {
        id(self.provider, &self.session_id)
    }
}

/// The id the island lists a session by, apart from every other agent's.
pub fn id(provider: Provider, session: &str) -> String {
    format!("{}:{session}", provider.key())
}

#[derive(Debug, Default)]
pub struct Decoded {
    pub events: Vec<AgentEvent>,
    /// An OpenCode permission request: (session, request), answered on the same connection.
    pub permission: Option<(String, String)>,
    /// OpenCode's plugin or Pi's extension listening for replies the person types here.
    pub listens: bool,
    /// The session's own log, where the agent names one: Vibe's folder,
    /// Antigravity's transcript.
    pub transcript: Option<String>,
    /// A session Vibe's app-server proxy runs, which then answers its approvals.
    pub attached: Option<String>,
    /// The events come from the proxy, not from Vibe's hooks.
    pub from_proxy: bool,
    /// The input of a question the hook holds, handed back whole with the
    /// answers (ZCode).
    pub input: Option<Map<String, Value>>,
    /// Qwen Code's prompt id, which its tools and its stop carry, and what
    /// the event says of the turn (#239).
    pub turn: Option<String>,
    pub qwen: Option<super::qwen::Fact>,
    /// The reply a Factory Droid `Stop` names, read from its transcript with
    /// previews on (#242).
    pub reply_id: Option<String>,
    /// The question or plan a CodeBuddy note says its dialog asks, read from
    /// the session's transcript by the service (#319).
    pub dialog_tool: Option<String>,
    /// The question or plan review MiniMax waits on, by its own id (#320).
    pub wait_id: Option<String>,
    /// The rules a Qoder permission request suggests, which Always adds (#318).
    pub suggestions: Option<Value>,
    /// The agent's version, where its hook names it (Copilot CLI's
    /// `COPILOT_CLI_BINARY_VERSION`, #417; OpenCode 2's plugin, #424).
    pub version: Option<String>,
    pub provider: Option<Provider>,
    pub pid: i32,
}

/// Whether the input is an envelope from another agent, told cheaply.
pub fn is_envelope(data: &[u8]) -> bool {
    contains(data, b"\"openbar\":")
}

/// Whether the hook waits for the island's answer: an OpenCode, ZCode or
/// Qwen Code permission, or OpenCode's plugin or Pi's extension listening.
pub fn waits(data: &[u8]) -> bool {
    if !is_envelope(data)
        || !(contains(data, b"\"opencode\"")
            || contains(data, b"\"pi\"")
            || contains(data, b"\"openclaw\"")
            || contains(data, b"\"amp\"")
            || contains(data, b"\"deepseek\"")
            || contains(data, b"\"mimo\"")
            || contains(data, b"\"proxy\"")
            || contains(data, b"\"zcode\"")
            || contains(data, b"\"qwen\"")
            || contains(data, b"\"kiro\"")
            || contains(data, b"\"codebuddy\"")
            || contains(data, b"\"commandcode\"")
            || contains(data, b"\"minimax\"")
            || contains(data, b"\"ohmypi\"")
            || contains(data, b"\"qoder\"")
            || contains(data, b"\"kilo\"")
            || contains(data, b"\"traecli\""))
    {
        return false;
    }
    let Ok(json) = serde_json::from_slice::<Value>(data) else {
        return false;
    };
    let kind = json.pointer("/event/kind").and_then(Value::as_str);
    match json.get(KEY).and_then(Value::as_str) {
        Some("opencode" | "openclaw") => matches!(kind, Some("permission" | "listen")),
        // DeepSeek Harness's, MiMo Code's and Kilo Code's plugins, Command Code's mod and
        // Oh My Pi's extension hold their questions open too (#321, #322, #324, #323, #315).
        Some("deepseek" | "commandcode" | "mimo" | "ohmypi" | "kilo") => {
            matches!(kind, Some("permission" | "ask" | "listen"))
        }
        Some("pi" | "amp") => kind == Some("listen"),
        // Vibe's proxy holds the connection of an approval or a question, which the island answers.
        Some("vibe") => {
            json.get("hook").and_then(Value::as_str) == Some("proxy")
                && matches!(kind, Some("approval" | "question"))
        }
        // ZCode's permission hook prints the island's answer, and so does
        // Kiro CLI's: Kiro shows its dialog only once the hook answered nothing.
        // So does CodeBuddy Code's: it asks in its dialog only once the hook answered nothing (#319).
        // So does MiniMax's, which it gives ten seconds (#320).
        // So does Qoder's, whose dialog is up meanwhile, as ZCode's (#318).
        // So does TRAE CLI's: it asks in its dialog only once the hook answered nothing (#317).
        Some("zcode" | "kiro" | "codebuddy" | "minimax" | "qoder" | "traecli") => {
            json.get("hook").and_then(Value::as_str) == Some("PermissionRequest")
        }
        // So does Qwen Code's, but for a question or a plan, which only its own dialog takes.
        Some("qwen") => {
            json.get("hook").and_then(Value::as_str) == Some("PermissionRequest")
                && !super::qwen::asked_in_qwen(
                    json.pointer("/event/tool_name")
                        .and_then(Value::as_str)
                        .unwrap_or(""),
                )
        }
        _ => false,
    }
}

fn contains(data: &[u8], needle: &[u8]) -> bool {
    data.windows(needle.len()).any(|w| w == needle)
}

/// The envelope's key for the config folder's tag or tool id a hook was
/// written for (#236).
pub const VIA: &str = "via";

/// Whether a tag is one the island made: only these go into a command.
pub fn is_tag(text: &str) -> bool {
    !text.is_empty()
        && text.len() <= 40
        && text.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}

/// The config folder's tag or tool id of a session heard through hooks the
/// Hooks page wrote (#236): Codex's from a second Codex home, a tool's.
pub fn via_of(provider: Provider, session: &str) -> Option<&str> {
    matches!(provider, Provider::Codex | Provider::Custom)
        .then(|| session.split_once(':').map(|(via, _)| via))
        .flatten()
}

pub fn decode(data: &[u8], now: Time, policy: ContentPolicy) -> Option<Decoded> {
    let json: Value = serde_json::from_slice(data).ok()?;
    let provider = Provider::from_key(json.get(KEY)?.as_str()?)?;
    let via = json
        .get(VIA)
        .and_then(Value::as_str)
        .filter(|v| is_tag(v))
        .map(str::to_owned);
    // Codex and the tools added by hand are heard only through hooks naming their folder or tool.
    if !provider.reports_through_hooks()
        && !(matches!(provider, Provider::Codex | Provider::Custom) && via.is_some())
    {
        return None;
    }
    let event = json.get("event")?.as_object()?;
    let pid = json.get("pid").and_then(Value::as_i64).unwrap_or(0) as i32;
    let hook = json
        .get("hook")
        .and_then(Value::as_str)
        .or_else(|| str_of(event.get("hook_event_name")))
        .unwrap_or("")
        .to_owned();
    let mut decoded = Decoded {
        provider: Some(provider),
        pid,
        version: json
            .get("version")
            .and_then(Value::as_str)
            .filter(|v| !v.is_empty() && v.len() <= 40)
            .map(str::to_owned),
        ..Default::default()
    };
    match provider {
        Provider::Gemini => {
            decoded.events = gemini(&hook, event, pid, now, policy);
            // Its log tells when a dialog was turned down, which no hook does (#417).
            decoded.transcript = text(event, "transcript_path");
        }
        Provider::Copilot => decoded.events = copilot(&hook, event, pid, now, policy),
        Provider::Cursor => decoded.events = cursor(&hook, event, pid, now, policy),
        Provider::Opencode
        | Provider::Pi
        | Provider::Openclaw
        | Provider::Amp
        | Provider::Deepseek
        | Provider::Commandcode
        | Provider::Mimo
        | Provider::Ohmypi
        | Provider::Kilo => {
            plugin(provider, event, pid, now, policy, &mut decoded);
            // OpenCode 2's sessions live in its background server (#424).
            if provider == Provider::Opencode && opencode_served(decoded.version.as_deref()) {
                decoded.events = std::mem::take(&mut decoded.events)
                    .into_iter()
                    .flat_map(|event| {
                        let served = (event.kind != Kind::Ended).then(|| AgentEvent {
                            kind: Kind::Client(OPENCODE_SERVER_CLIENT.to_owned()),
                            ..event.clone()
                        });
                        served.into_iter().chain(std::iter::once(event))
                    })
                    .collect();
            }
        }
        Provider::Vibe if hook == "proxy" => vibe_proxy(event, now, &mut decoded),
        Provider::Vibe => {
            decoded.events = vibe(&hook, event, pid, now, policy);
            decoded.transcript = text(event, "transcript_path");
        }
        Provider::Devin => {
            decoded.events = claude_style(Provider::Devin, &hook, event, pid, now, policy, None)
        }
        Provider::Codex | Provider::Custom => {
            decoded.events = claude_style(provider, &hook, event, pid, now, policy, via.as_deref())
        }
        Provider::Antigravity => {
            decoded.events = antigravity(&hook, event, pid, now, policy);
            decoded.transcript = text(event, "transcriptPath");
        }
        Provider::Zcode => zcode(&hook, event, pid, now, policy, &mut decoded),
        Provider::Qwen => qwen(&hook, event, pid, now, policy, &mut decoded),
        Provider::Droid => droid(&hook, event, pid, now, policy, &mut decoded),
        Provider::Kimi => decoded.events = kimi(&hook, event, pid, now, policy),
        Provider::Kiro => kiro(&hook, event, pid, now, policy, &mut decoded),
        Provider::Codebuddy => codebuddy(&hook, event, pid, now, policy, &mut decoded),
        Provider::Minimax => minimax(&hook, event, pid, now, policy, &mut decoded),
        Provider::Qoder => qoder(&hook, event, pid, now, policy, &mut decoded),
        Provider::Trae => decoded.events = trae(&hook, event, pid, now, policy),
        Provider::Traecli => traecli(&hook, event, pid, now, policy, &mut decoded),
        Provider::Hermes => decoded.events = hermes(&hook, event, pid, now, policy),
        Provider::Grok => {
            decoded.events = grok(&hook, event, pid, now, policy);
            decoded.transcript = text(event, "transcriptPath");
        }
        // Cline and Goose are read from their own stores, and Aider from what
        // it keeps and shows, never through a hook (#241, #313, #314).
        Provider::Claude | Provider::Cline | Provider::Goose | Provider::Aider => return None,
    }
    Some(decoded)
}

fn text(json: &Map<String, Value>, key: &str) -> Option<String> {
    str_of(json.get(key))
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

fn number(value: Option<&Value>) -> i64 {
    value.and_then(Value::as_i64).unwrap_or(0)
}

/// An ISO 8601 time, or milliseconds since 1970.
pub fn timestamp(value: Option<&Value>) -> Option<Time> {
    match value? {
        Value::Number(n) => n.as_f64().filter(|v| *v > 1e12).map(|v| v / 1000.0),
        Value::String(s) => chrono::DateTime::parse_from_rfc3339(s)
            .ok()
            .map(|d| d.timestamp_millis() as f64 / 1000.0),
        _ => None,
    }
}

pub(crate) fn reply_preview(value: Option<&Value>) -> Option<String> {
    super::models::reply(str_of(value), REPLY_LIMIT)
}

/// Tool arguments, given as an object or as JSON text.
pub fn arguments(value: Option<&Value>) -> Map<String, Value> {
    match value {
        Some(Value::Object(map)) => map.clone(),
        Some(Value::String(s)) => serde_json::from_str::<Value>(s)
            .ok()
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default(),
        _ => Map::new(),
    }
}

pub(crate) fn tool_use(
    name: &str,
    input: &Map<String, Value>,
    at: Time,
    policy: ContentPolicy,
) -> ToolUse {
    let name = if name.is_empty() { "Tool" } else { name };
    let mut tool = ToolUse::new(
        &format!("{:x}", rand_id()),
        name,
        policy.previews.then(|| summary(name, input)).flatten(),
        at,
    );
    tool.input_key = Some(tool_summary::input_key(name, input));
    tool.handoff = super::handoff::seen_of(name, input, policy.previews);
    tool
}

pub(crate) fn rand_id() -> u128 {
    use std::hash::{BuildHasher, Hasher};
    let mut hasher = std::collections::hash_map::RandomState::new().build_hasher();
    hasher.write_u128(
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0),
    );
    hasher.finish() as u128
}

fn first_line(text: &str) -> String {
    tool_summary::clip(text.lines().next().unwrap_or("").trim())
}

fn waiting_permission(
    tool: &str,
    detail: String,
    offers_always: bool,
    at: Time,
    request: &str,
) -> Permission {
    let line = first_line(&detail);
    let mut permission = Permission::new(
        request,
        if tool.is_empty() { "Tool" } else { tool },
        (!line.is_empty()).then_some(line.as_str()),
        offers_always,
        at,
    );
    permission.detail = detail;
    permission
}

// MARK: Gemini CLI

fn gemini(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "session_id") else {
        return vec![];
    };
    let cwd = text(json, "cwd");
    let date = timestamp(json.get("timestamp")).unwrap_or(now);
    let event = |kind| {
        vec![AgentEvent {
            provider: Provider::Gemini,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date,
            kind,
        }]
    };
    let tool = name(
        Provider::Gemini,
        str_of(json.get("tool_name")).unwrap_or(""),
    );
    let input = arguments(json.get("tool_input"));
    match hook {
        "SessionStart" => event(Kind::Started),
        "SessionEnd" => event(Kind::Ended),
        "BeforeAgent" => event(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        "AfterAgent" => {
            // Gemini CLI writes this when the turn ended with no text, as on an error.
            let reply =
                reply_preview(json.get("prompt_response")).filter(|t| t != "[no response text]");
            event(Kind::Stopped {
                last_text: reply.filter(|_| policy.previews),
                failed: false,
            })
        }
        "BeforeTool" => event(Kind::ToolStarted(tool_use(&tool, &input, date, policy))),
        "AfterTool" => {
            let failed = json
                .get("tool_response")
                .and_then(|r| r.get("error"))
                .is_some_and(|e| !e.is_null());
            // The tool ran: its dialog, if any, was answered, here or in Gemini (#417).
            let mut events = event(Kind::PermissionSettled(None));
            events.extend(event(Kind::ToolFinished {
                id: None,
                input_key: Some(tool_summary::input_key(&tool, &input)),
                name: tool,
                failed,
                started: None,
            }));
            events
        }
        "Notification" if str_of(json.get("notification_type")) == Some("ToolPermission") => {
            let details = json
                .get("details")
                .and_then(Value::as_object)
                .cloned()
                .unwrap_or_default();
            let asked = name(
                Provider::Gemini,
                str_of(details.get("toolName"))
                    .or_else(|| str_of(details.get("type")))
                    .unwrap_or(""),
            );
            // The command, file or address the dialog names is what the person
            // allows, whole, so the card can allow it (#417); its message alone
            // is only a summary, which only Deny answers.
            let urls = details
                .get("urls")
                .and_then(Value::as_array)
                .map(|list| {
                    list.iter()
                        .filter_map(Value::as_str)
                        .filter(|u| !u.is_empty())
                        .collect::<Vec<_>>()
                        .join("\n")
                })
                .filter(|u| !u.is_empty());
            let subject = ["command", "filePath", "fileName", "url"]
                .iter()
                .find_map(|k| text(&details, k))
                .or(urls);
            let complete = subject.is_some();
            let detail = subject
                .or_else(|| text(json, "message"))
                .unwrap_or_default();
            let mut permission = waiting_permission(
                &asked,
                detail.clone(),
                super::terminal_approvals::gemini_offers_always(&details),
                date,
                &format!("{:x}", rand_id()),
            );
            permission.set_content(&detail, complete, Some(detail.chars().count()));
            permission.diffs = file_diff::gemini(&details);
            event(Kind::Permission(permission))
        }
        _ => vec![],
    }
}

// MARK: Copilot CLI

fn copilot(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "sessionId").or_else(|| text(json, "session_id")) else {
        return vec![];
    };
    let cwd = text(json, "cwd");
    let date = timestamp(json.get("timestamp")).unwrap_or(now);
    let event = |kind| {
        vec![AgentEvent {
            provider: Provider::Copilot,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date,
            kind,
        }]
    };
    let tool = name(
        Provider::Copilot,
        str_of(json.get("toolName")).unwrap_or(""),
    );
    let input = arguments(json.get("toolArgs"));
    match hook {
        "sessionStart" => event(Kind::Started),
        "sessionEnd" => event(Kind::Ended),
        "userPromptSubmitted" => event(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        "preToolUse" => {
            // What its dialog would ask, kept until its notification says it asks (#417).
            let mut events = event(Kind::ToolStarted(tool_use(&tool, &input, date, policy)));
            let claude = super::terminal_approvals::copilot_arguments(&input);
            // Its PowerShell reads as a shell command, as Bash does.
            let shell = tool == "PowerShell";
            let mut asked = grok_ask(
                if shell { "Bash" } else { &tool },
                &claude,
                cwd.as_deref(),
                false,
                date,
            );
            if shell {
                asked.tool = tool.clone();
            }
            // The key its tool's own run is matched by.
            asked.input_key = Some(tool_summary::input_key(&tool, &input));
            events.extend(event(Kind::MayAsk(asked)));
            events
        }
        "postToolUse" | "postToolUseFailure" => {
            let result = json
                .get("toolResult")
                .and_then(|r| r.get("resultType"))
                .and_then(Value::as_str);
            // The tool ran or failed: its dialog, if any, was answered, here or in Copilot (#417).
            let mut events = event(Kind::PermissionSettled(None));
            events.extend(event(Kind::ToolFinished {
                id: None,
                input_key: Some(tool_summary::input_key(&tool, &input)),
                name: tool,
                failed: hook == "postToolUseFailure" || result.is_some_and(|r| r != "success"),
                started: None,
            }));
            events
        }
        "agentStop" => event(Kind::Stopped {
            last_text: None,
            failed: false,
        }),
        "errorOccurred" if json.get("recoverable").and_then(Value::as_bool) == Some(false) => {
            event(Kind::Stopped {
                last_text: None,
                failed: true,
            })
        }
        "notification" => match str_of(json.get("notification_type")) {
            Some("permission_prompt") => {
                // Filled in from the tool the session's last preToolUse named;
                // its message where none did (#417).
                let message = text(json, "message")
                    .or_else(|| text(json, "title"))
                    .unwrap_or_default();
                let mut permission =
                    waiting_permission("", message, false, date, &format!("{:x}", rand_id()));
                permission.tool = String::new();
                event(Kind::Permission(permission))
            }
            Some("elicitation_dialog") => event(Kind::Question),
            _ => vec![],
        },
        _ => vec![],
    }
}

// MARK: Cursor

fn cursor(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "conversation_id").or_else(|| text(json, "session_id")) else {
        return vec![];
    };
    let cwd = json
        .get("workspace_roots")
        .and_then(Value::as_array)
        .and_then(|roots| {
            roots
                .iter()
                .filter_map(Value::as_str)
                .find(|r| !r.is_empty())
        })
        .map(str::to_owned)
        .or_else(|| text(json, "cwd"));
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Cursor,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    if let Some(model) = text(json, "model") {
        add(Kind::Model(model));
    }
    let tool = name(
        Provider::Cursor,
        str_of(json.get("tool_name")).unwrap_or(""),
    );
    match hook {
        "sessionStart" => add(Kind::Started),
        "sessionEnd" => add(Kind::Ended),
        "beforeSubmitPrompt" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        "afterAgentThought" => add(Kind::Working),
        "afterAgentResponse" => match reply_preview(json.get("text")).filter(|_| policy.previews) {
            Some(text) => add(Kind::Reply(text)),
            None => add(Kind::Working),
        },
        "postToolUse" | "postToolUseFailure" => {
            let input = arguments(json.get("tool_input"));
            let seconds = json
                .get("duration")
                .and_then(Value::as_f64)
                .map(|ms| ms / 1000.0);
            add(Kind::ToolFinished {
                id: text(json, "tool_use_id"),
                input_key: Some(tool_summary::input_key(&tool, &input)),
                name: tool,
                failed: hook == "postToolUseFailure",
                started: seconds.map(|s| now - s),
            })
        }
        "stop" => add(Kind::Stopped {
            last_text: None,
            failed: str_of(json.get("status")).is_some_and(|s| s != "completed"),
        }),
        _ => {}
    }
    events
}

// MARK: OpenCode

// MARK: Mistral Vibe

/// Mistral Vibe's hooks.toml hooks (its bundled `vibe` skill, "Hooks"). A
/// notification only tells of an approval or a question, answered in Vibe;
/// the end of the person's turn is heard from it too.
fn vibe(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "session_id") else {
        return vec![];
    };
    // A subagent's hooks name the session it works for; its tools are the parent's.
    if text(json, "parent_session_id").is_some() {
        return vec![];
    }
    let cwd = text(json, "cwd");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Vibe,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let tool = name(Provider::Vibe, str_of(json.get("tool_name")).unwrap_or(""));
    let input = arguments(json.get("tool_input"));
    match hook {
        "session_start" => {
            add(Kind::Started);
            if let Some(model) = text(json, "model") {
                add(Kind::Model(model));
            }
        }
        "session_end" => add(Kind::Ended),
        "pre_agent" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        "pre_tool" => {
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(id) = text(json, "tool_call_id") {
                use_.id = id;
            }
            add(Kind::ToolStarted(use_));
        }
        "post_tool" => add(Kind::ToolFinished {
            id: text(json, "tool_call_id"),
            input_key: Some(tool_summary::input_key(&tool, &input)),
            name: tool,
            failed: str_of(json.get("tool_status")) == Some("failure"),
            started: None,
        }),
        "notification" => match str_of(json.get("notification_type")) {
            Some("approval_requested") => {
                let asked = name(Provider::Vibe, str_of(json.get("tool_name")).unwrap_or(""));
                let message = text(json, "message").unwrap_or_default();
                add(Kind::Permission(waiting_permission(
                    &asked,
                    message,
                    false,
                    now,
                    &format!("{:x}", rand_id()),
                )));
            }
            Some("question_asked") => add(Kind::Question),
            Some("turn_completed") => add(Kind::Stopped {
                last_text: None,
                failed: false,
            }),
            Some("turn_failed") => add(Kind::Stopped {
                last_text: None,
                failed: true,
            }),
            _ => {}
        },
        _ => {}
    }
    events
}

// MARK: Mistral Vibe's app-server proxy

/// What the proxy a New session runs Vibe's server through tells the island
/// (`vibe_proxy`): a session it serves, an approval or question the island
/// can answer, and one answered elsewhere.
fn vibe_proxy(json: &Map<String, Value>, now: Time, decoded: &mut Decoded) {
    decoded.from_proxy = true;
    let kind = text(json, "kind").unwrap_or_default();
    let Some(session) = text(json, "session") else {
        return;
    };
    let request = text(json, "request");
    if request.is_none() && kind != "attach" {
        return;
    }
    let cwd = text(json, "cwd");
    // The proxy's pid is not the agent's: the hooks name that.
    let mut add = |kind| {
        decoded.events.push(AgentEvent {
            provider: Provider::Vibe,
            session_id: session.clone(),
            pid: 0,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    match kind.as_str() {
        "attach" => decoded.attached = Some(session.clone()),
        "settled" => add(Kind::PermissionSettled(request.clone())),
        "approval" => {
            let raw = text(json, "tool").unwrap_or_default();
            let tool = name(Provider::Vibe, &raw);
            let input = json
                .get("input")
                .and_then(Value::as_object)
                .cloned()
                .unwrap_or_default();
            let detail = ["command", "file_path", "path", "url"]
                .iter()
                .filter_map(|key| str_of(input.get(*key)).filter(|s| !s.is_empty()))
                .next()
                .map(str::to_owned)
                .unwrap_or_else(|| {
                    if input.is_empty() {
                        String::new()
                    } else {
                        tool_summary::arguments(&input)
                    }
                });
            let request = request.clone().unwrap_or_default();
            decoded.permission = Some((session.clone(), request.clone()));
            let always = json.get("always").and_then(Value::as_bool).unwrap_or(false);
            let mut permission = waiting_permission(&tool, String::new(), always, now, &request);
            permission.summary = Some(first_line(&detail)).filter(|s| !s.is_empty());
            permission.set_content(&detail, true, Some(detail.chars().count()));
            add(Kind::HeldPermission(permission));
        }
        "question" => {
            let questions = questions_of(json);
            let Some(first) = questions.first() else {
                return;
            };
            let request = request.clone().unwrap_or_default();
            decoded.permission = Some((session.clone(), request.clone()));
            let mut permission =
                waiting_permission(Question::TOOL, String::new(), false, now, &request);
            permission.summary = Some(tool_summary::clip(&first.question));
            permission.questions = questions;
            add(Kind::HeldPermission(permission));
        }
        _ => {}
    }
}

/// The questions a plugin or proxy names, each with its options (Vibe's
/// proxy, DeepSeek Harness's plugin).
fn questions_of(json: &Map<String, Value>) -> Vec<Question> {
    json.get("questions")
        .and_then(Value::as_array)
        .map(|list| {
            list.iter()
                .filter_map(|item| {
                    let item = item.as_object()?;
                    let asked = text(item, "question").filter(|s| !s.is_empty())?;
                    Some(Question {
                        question: asked,
                        header: text(item, "header"),
                        options: item
                            .get("options")
                            .and_then(Value::as_array)
                            .map(|options| {
                                options
                                    .iter()
                                    .filter_map(|option| {
                                        let option = option.as_object()?;
                                        let label =
                                            text(option, "label").filter(|s| !s.is_empty())?;
                                        Some(QuestionOption {
                                            label,
                                            description: text(option, "description"),
                                            preview: None,
                                        })
                                    })
                                    .collect()
                            })
                            .unwrap_or_default(),
                        multi_select: item
                            .get("multiSelect")
                            .and_then(Value::as_bool)
                            .unwrap_or(false),
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

/// What the proxy passes on to Vibe for the person's decision on a request.
pub fn vibe_reply(
    decision: &super::hook_message::Decision,
    questions: &[Question],
) -> Option<Vec<u8>> {
    use super::hook_message::{DENY_MESSAGE, Decision};
    let reply = match decision {
        Decision::Allow | Decision::ApprovePlan(_) => json!({ "decision": "approve" }),
        Decision::AllowAlways => json!({ "decision": "approve_for_session" }),
        Decision::Deny if questions.is_empty() => {
            json!({ "decision": "deny", "feedback": DENY_MESSAGE })
        }
        Decision::Deny => json!({ "cancelled": true }),
        Decision::Answer(answers) => {
            let given: Vec<Value> = questions
                .iter()
                .filter_map(|question| {
                    let picked = answers.get(&question.question).filter(|p| !p.is_empty())?;
                    let listed: Vec<&str> =
                        question.options.iter().map(|o| o.label.as_str()).collect();
                    Some(json!({
                        "question": question.question,
                        "answer": picked.join(", "),
                        "isOther": !picked.iter().all(|p| listed.contains(&p.as_str())),
                    }))
                })
                .collect();
            if given.is_empty() || given.len() != questions.len() {
                return None;
            }
            json!({ "answers": given })
        }
    };
    serde_json::to_vec(&reply).ok()
}

// MARK: Devin CLI

/// Devin CLI's hooks, in Claude Code's format (docs.devin.ai, "Lifecycle
/// Hooks"). Its payloads carry no folder; the island reads the agent's. A
/// permission is heard and answered in Devin.
/// Hooks in Claude Code's format: Devin CLI's, whose payloads carry no
/// folder (the island reads the agent's), and those the Hooks page writes
/// for a second Codex home or a tool added by hand (#236), whose session ids
/// carry `via` so they stay apart from Codex's server and from each other.
/// A permission is heard and answered in the agent.
fn claude_style(
    provider: Provider,
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    via: Option<&str>,
) -> Vec<AgentEvent> {
    let Some(own) = text(json, "session_id") else {
        return vec![];
    };
    let session = match via {
        Some(via) => format!("{via}:{own}"),
        None => own,
    };
    let cwd = text(json, "cwd");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("tool_name")).unwrap_or("");
    let tool = name(provider, raw);
    let input = arguments(json.get("tool_input"));
    match hook {
        "SessionStart" => add(Kind::Started),
        "SessionEnd" => add(Kind::Ended),
        "UserPromptSubmit" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        // Devin's question to the person is a tool of its own.
        "PreToolUse" if raw == "ask_user_question" => add(Kind::Question),
        "PreToolUse" => add(Kind::ToolStarted(tool_use(&tool, &input, now, policy))),
        "PostToolUse" if raw == "ask_user_question" => add(Kind::PermissionSettled(None)),
        "PostToolUse" => add(Kind::ToolFinished {
            id: None,
            input_key: Some(tool_summary::input_key(&tool, &input)),
            name: tool,
            failed: json
                .get("tool_response")
                .and_then(|r| r.get("success"))
                .and_then(Value::as_bool)
                == Some(false),
            started: None,
        }),
        "PermissionRequest" => {
            let detail = ["command", "file_path", "path", "url"]
                .iter()
                .find_map(|k| text(&input, k))
                .unwrap_or_else(|| {
                    if input.is_empty() {
                        String::new()
                    } else {
                        tool_summary::arguments(&input)
                    }
                });
            add(Kind::Permission(waiting_permission(
                &tool,
                detail,
                false,
                now,
                &format!("{:x}", rand_id()),
            )));
        }
        "PostToolUseFailure" => add(Kind::ToolFinished {
            id: None,
            input_key: Some(tool_summary::input_key(&tool, &input)),
            name: tool,
            failed: true,
            started: None,
        }),
        "Stop" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| reply_preview(json.get("last_assistant_message")))
                .flatten(),
            failed: false,
        }),
        _ => {}
    }
    if provider != Provider::Devin
        && let Some(model) = text(json, "model")
    {
        add(Kind::Model(model));
    }
    events
}

/// Devin CLI reads the hooks in Claude Code's settings by default, so the
/// island's Claude Code hooks run in its sessions too; those are told apart
/// and let go. A hook in Claude Code's format is Devin's when its input has
/// Devin's per-turn id and none of the transcript every Claude Code hook
/// names, or when Devin's process ran it.
pub fn is_devin_payload(data: &[u8]) -> bool {
    if !contains(data, b"\"prompt_id\"") {
        return false;
    }
    serde_json::from_slice::<Value>(data)
        .is_ok_and(|json| json.get("prompt_id").is_some() && json.get("transcript_path").is_none())
}

pub fn is_devin_process(name: &str) -> bool {
    let name = name.to_lowercase();
    let name = name.strip_suffix(".exe").unwrap_or(&name);
    name == "devin" || name.starts_with("devin-") || name.starts_with("devin.")
}

// MARK: Hermes

/// Hermes Agent's shell hooks (AgentHookMessage.hermes): snake_case events,
/// each event's own fields under `extra`. Its gateway runs them for every
/// session, so their `cwd` is the gateway's and is left out: the service
/// reads the session's folder from Hermes's state.db. A dangerous command
/// and a question are told by `on_human_input_request`, a turn's end by
/// `on_session_end` and the client closing by `on_session_finalize`.
fn hermes(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "session_id") else {
        return vec![];
    };
    let empty = Map::new();
    let extra = json
        .get("extra")
        .and_then(Value::as_object)
        .unwrap_or(&empty);
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Hermes,
            session_id: session.clone(),
            pid,
            cwd: None,
            date: now,
            kind,
        })
    };
    // A session the island joins to answer through the gateway opens again
    // (`reason: resume`) under no client of its own.
    if let Some(platform) =
        text(extra, "platform").filter(|p| super::hermes::CLIENTS.contains(&p.as_str()))
        && text(extra, "reason").as_deref() != Some("resume")
    {
        add(Kind::Client(platform));
    }
    let raw = str_of(json.get("tool_name")).unwrap_or("");
    let tool = name(Provider::Hermes, raw);
    let input = hermes_input(raw, arguments(json.get("tool_input")));
    let call = text(extra, "tool_call_id");
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "on_session_open" => add(Kind::Started),
        "pre_llm_call" => {
            add(Kind::Prompt(if policy.previews {
                reply_preview(extra.get("user_message"))
            } else {
                None
            }));
            if let Some(model) = text(extra, "model") {
                add(Kind::Model(model));
            }
        }
        "pre_tool_call" => {
            // A question waits once Hermes asks; its choices are kept till then.
            if raw == "clarify" {
                if let Some(ask) = hermes_question(&input, now) {
                    add(Kind::MayAsk(ask));
                }
            } else {
                let mut tool = tool_use(&tool, &input, now, policy);
                if let Some(call) = &call {
                    tool.id = call.clone();
                }
                add(Kind::ToolStarted(tool));
            }
        }
        "post_tool_call" => {
            if raw == "clarify" {
                add(Kind::PermissionSettled(None));
            } else {
                let status = text(extra, "status");
                add(Kind::ToolFinished {
                    id: call,
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    name: tool,
                    failed: status.is_some_and(|s| s != "ok"),
                    started: None,
                });
            }
        }
        "on_human_input_request" => {
            let request = text(extra, "request_id").unwrap_or_else(|| format!("{:x}", rand_id()));
            match text(extra, "kind").as_deref() {
                Some("approval") => add(Kind::Permission(hermes_approval(
                    &text(extra, "prompt").unwrap_or_default(),
                    &request,
                    now,
                ))),
                // Filled in from the questions its clarify tool named.
                Some("clarify") => add(Kind::Permission(Permission::new(
                    &request, "", None, false, now,
                ))),
                // A sudo or vault password is only ever typed in Hermes.
                _ => add(Kind::Question),
            }
        }
        // Hermes asks one thing at a time in a session.
        "on_human_input_resolved" => add(Kind::PermissionSettled(None)),
        "on_session_end" => {
            // Each turn's end: done only when it completed.
            let done = flag(extra.get("completed"))
                && !flag(extra.get("failed"))
                && !flag(extra.get("interrupted"));
            add(Kind::Stopped {
                last_text: None,
                failed: !done,
            });
            if let Some(model) = text(extra, "model") {
                add(Kind::Model(model));
            }
        }
        "on_session_finalize" => add(Kind::Ended),
        _ => {}
    }
    events
}

/// A flag Hermes sends as a boolean, or as text where it was stringified.
fn flag(value: Option<&Value>) -> bool {
    match value {
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_i64().is_some_and(|n| n != 0),
        Some(Value::String(s)) => matches!(s.to_ascii_lowercase().as_str(), "true" | "1" | "yes"),
        _ => false,
    }
}

/// Hermes's tool arguments under the names Claude Code gives them: its file
/// tools name the file `path`.
pub fn hermes_input(tool: &str, mut input: Map<String, Value>) -> Map<String, Value> {
    if matches!(tool, "read_file" | "write_file" | "patch")
        && !input.contains_key("file_path")
        && let Some(path) = input.get("path").cloned()
    {
        input.insert("file_path".into(), path);
    }
    input
}

/// The card for a dangerous command Hermes asks about: the command as its
/// prompt shows it, secrets masked.
pub fn hermes_approval(command: &str, request: &str, at: Time) -> Permission {
    let mut input = Map::new();
    input.insert("command".into(), Value::String(command.to_owned()));
    let full = tool_summary::permission_detail("Bash", &input);
    let mut permission = Permission::new(
        request,
        "Bash",
        Some(first_line(command))
            .filter(|l| !l.is_empty())
            .as_deref(),
        false,
        at,
    );
    permission.set_content(&full, !command.is_empty(), Some(full.chars().count()));
    permission.input_key = Some(tool_summary::input_key("Bash", &input));
    permission
}

/// The questions a clarify call asks (one to five, each with up to four
/// choices, one pick or several, or none for a free answer), answered
/// through Hermes's gateway.
pub fn hermes_question(input: &Map<String, Value>, at: Time) -> Option<Permission> {
    let list = input.get("questions")?.as_array()?;
    let mut questions = Vec::new();
    for item in list {
        let item = item.as_object()?;
        let question = str_of(item.get("question"))?.trim();
        if question.is_empty() {
            return None;
        }
        let choices: Vec<&str> = item
            .get("choices")
            .and_then(Value::as_array)
            .map(|c| {
                c.iter()
                    .filter_map(Value::as_str)
                    .map(str::trim)
                    .filter(|c| !c.is_empty())
                    .collect()
            })
            .unwrap_or_default();
        questions.push(Question {
            question: question.to_owned(),
            header: None,
            options: choices.iter().map(|c| QuestionOption::new(c)).collect(),
            multi_select: flag(item.get("multi_select")) && !choices.is_empty(),
        });
    }
    let first = questions.first()?.question.clone();
    let mut permission = Permission::new(
        &format!("{:x}", rand_id()),
        "AskUserQuestion",
        Some(&first),
        false,
        at,
    );
    permission.questions = questions;
    Some(permission)
}

// MARK: ZCode

/// ZCode's hooks (zcode.z.ai/en/docs/hooks), in Claude Code's format with
/// camelCase copies beside. Its permission hook runs while ZCode's own
/// prompt is up: the island's answer, printed by the hook, wins if it comes
/// first, and ZCode stops the hook when the person answers there. A
/// question is a permission for `AskUserQuestion`, answered with the
/// question's input and the answers in it. It has no hook at its end: a
/// session goes when its process does (AgentHookMessage.zcode).
fn zcode(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    let Some(session) = text(json, "session_id").or_else(|| text(json, "sessionId")) else {
        return;
    };
    let cwd = text(json, "cwd");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Zcode,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("tool_name"))
        .or_else(|| str_of(json.get("toolName")))
        .unwrap_or("");
    let tool = name(Provider::Zcode, raw);
    let input = arguments(json.get("tool_input").or_else(|| json.get("toolInput")));
    let call = text(json, "tool_use_id").or_else(|| text(json, "toolCallId"));
    let asks = tool == Question::TOOL;
    let event = text(json, "hook_event_name")
        .or_else(|| text(json, "hookEventName"))
        .unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => {
            add(Kind::Started);
            if let Some(model) = zcode_model(str_of(json.get("model"))) {
                add(Kind::Model(model));
            }
        }
        "UserPromptSubmit" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        // A question is told by its permission request.
        "PreToolUse" if asks => {}
        "PreToolUse" => {
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(call) = &call {
                use_.id = call.clone();
            }
            add(Kind::ToolStarted(use_));
        }
        "PermissionRequest" => {
            let request = call
                .clone()
                .or_else(|| text(json, "requestId"))
                .unwrap_or_else(|| format!("{:x}", rand_id()));
            let questions = if asks {
                Question::questions_in(&input).unwrap_or_default()
            } else {
                Vec::new()
            };
            // A question the island can't show is answered in ZCode.
            if asks && questions.is_empty() {
                add(Kind::Question);
            } else {
                decoded.permission = Some((session.clone(), request.clone()));
                if !questions.is_empty() {
                    decoded.input = Some(input.clone());
                }
                // ZCode's tools take Claude Code's names and arguments, so
                // the request reads as Claude Code's, whatever the previews.
                let full = tool_summary::permission_detail(&tool, &input);
                let complete = tool != "Bash"
                    || input
                        .get("command")
                        .and_then(Value::as_str)
                        .is_some_and(|s| !s.is_empty());
                let mut permission = Permission {
                    request_id: request,
                    tool: if tool.is_empty() {
                        "Tool".to_owned()
                    } else {
                        tool.clone()
                    },
                    summary: questions
                        .first()
                        .map(|q| tool_summary::clip(&q.question))
                        .or_else(|| tool_summary::summary(&tool, &input)),
                    detail: String::new(),
                    content: None,
                    offers_always: false,
                    since: now,
                    tool_id: None,
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    questions,
                    diffs: file_diff::diffs(&tool, &input, cwd.as_deref()),
                    plan_modes: Vec::new(),
                    risk: super::risk::Risk::Unassessed,
                };
                permission.set_content(&full, complete, Some(full.chars().count()));
                add(Kind::HeldPermission(permission));
            }
        }
        "PostToolUse" | "PostToolUseFailure" => {
            // The tool ran or failed: its request, if any, was answered, here or in ZCode.
            add(Kind::PermissionSettled(call.clone()));
            if !asks {
                add(Kind::ToolFinished {
                    id: call,
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    name: tool,
                    failed: event == "PostToolUseFailure",
                    started: None,
                });
            }
        }
        "Stop" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| {
                    reply_preview(
                        json.get("last_assistant_message")
                            .or_else(|| json.get("responseText")),
                    )
                })
                .flatten(),
            failed: false,
        }),
        _ => {}
    }
    decoded.events = events;
}

/// The model ZCode names as `provider/model`, without the provider.
pub fn zcode_model(named: Option<&str>) -> Option<String> {
    let named = named.filter(|n| !n.is_empty())?;
    match named.split_once('/') {
        Some((_, model)) => (!model.is_empty()).then(|| model.to_owned()),
        None => Some(named.to_owned()),
    }
}

/// What a task started in ZCode's app without a project is called: it runs
/// in a folder of the app's own, `.zcode/workspace/default` or `draft-<id>`.
pub const ZCODE_TASK: &str = "ZCode task";

/// What a ZCode session's folder is called (AgentHookMessage.zcodeProject).
pub fn zcode_project(cwd: &str) -> String {
    let parts: Vec<&str> = cwd.split(['/', '\\']).filter(|p| !p.is_empty()).collect();
    let n = parts.len();
    if n >= 3 && parts[n - 3] == ".zcode" && parts[n - 2] == "workspace" {
        return ZCODE_TASK.to_owned();
    }
    project_name(cwd)
}

/// What ZCode's permission hook prints for the person's decision, as Claude
/// Code's does. Answers go back in the question's own input, each as one
/// text, as ZCode keeps them; a skipped question is a deny.
pub fn zcode_reply(
    decision: &super::hook_message::Decision,
    input: Option<&Map<String, Value>>,
) -> Option<Vec<u8>> {
    use super::hook_message::{DENY_MESSAGE, Decision, SKIP_MESSAGE};
    let body = match decision {
        Decision::Allow | Decision::AllowAlways | Decision::ApprovePlan(_) => {
            json!({"behavior": "allow"})
        }
        Decision::Deny => json!({
            "behavior": "deny",
            "message": if input.is_some() { SKIP_MESSAGE } else { DENY_MESSAGE },
        }),
        Decision::Answer(answers) => {
            let mut updated = input?.clone();
            let given: Map<String, Value> = answers
                .iter()
                .map(|(question, picked)| (question.clone(), json!(picked.join(", "))))
                .collect();
            updated.insert("answers".into(), Value::Object(given));
            json!({"behavior": "allow", "updatedInput": updated})
        }
    };
    serde_json::to_vec(
        &json!({"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": body}}),
    )
    .ok()
}

// MARK: Qwen Code

/// Qwen Code's hooks (docs/users/features/hooks.md in its repository), in
/// Claude Code's format (AgentHookMessage.qwen). Its permission hook runs
/// before its dialog shows: a tool's request is held for the island, a
/// question's or a plan's is let go and answered in its dialog, by keys. A
/// turn cancelled with Escape ends with `idle_prompt` and no `Stop`;
/// `qwen::Turns` tells which `idle_prompt` ends one.
fn qwen(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    use super::qwen::{Fact, PLAN_MODES, PLAN_TOOL, QUESTION_TOOL, asked_in_qwen};
    let Some(session) = text(json, "session_id") else {
        return;
    };
    let cwd = text(json, "cwd");
    decoded.turn = text(json, "prompt_id");
    decoded.transcript = text(json, "transcript_path");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Qwen,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("tool_name")).unwrap_or("");
    let tool = name(Provider::Qwen, raw);
    let input = arguments(json.get("tool_input"));
    let call = text(json, "tool_use_id").or_else(|| text(json, "tool_call_id"));
    let in_qwen = asked_in_qwen(raw);
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => {
            add(Kind::Started);
            if let Some(model) = text(json, "model") {
                add(Kind::Model(model));
            }
        }
        "SessionEnd" => add(Kind::Ended),
        "UserPromptSubmit" => {
            // The same prompt goes on after each tool, with no text of its own.
            let prompt = str_of(json.get("prompt")).unwrap_or("");
            if !prompt.is_empty() {
                decoded.qwen = Some(Fact::Prompt);
                add(Kind::Prompt(
                    policy
                        .previews
                        .then(|| reply_preview(json.get("prompt")))
                        .flatten(),
                ));
            }
        }
        "PreToolUse" => {
            decoded.qwen = Some(Fact::Tool);
            // A question or a plan is told by its permission request.
            if !in_qwen {
                let mut use_ = tool_use(&tool, &input, now, policy);
                if let Some(call) = &call {
                    use_.id = call.clone();
                }
                add(Kind::ToolStarted(use_));
            }
        }
        "PermissionRequest" => {
            decoded.qwen = Some(Fact::Asked);
            let questions = if raw == QUESTION_TOOL {
                Question::questions_in(&input).unwrap_or_default()
            } else {
                Vec::new()
            };
            // A question the island can't show is answered in Qwen Code.
            if raw == QUESTION_TOOL && questions.is_empty() {
                add(Kind::Question);
            } else {
                let request = format!("{:x}", rand_id());
                // Qwen Code's tools take Claude Code's arguments, so the
                // request reads as Claude Code's, whatever the previews.
                let full = tool_summary::permission_detail(&tool, &input);
                let complete = tool != "Bash"
                    || input
                        .get("command")
                        .and_then(Value::as_str)
                        .is_some_and(|s| !s.is_empty());
                let mut permission = Permission {
                    request_id: request.clone(),
                    tool: if tool.is_empty() {
                        "Tool".to_owned()
                    } else {
                        tool.clone()
                    },
                    summary: questions
                        .first()
                        .map(|q| tool_summary::clip(&q.question))
                        .or_else(|| tool_summary::summary(&tool, &input)),
                    detail: String::new(),
                    content: None,
                    offers_always: false,
                    since: now,
                    tool_id: None,
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    questions,
                    diffs: file_diff::diffs(&tool, &input, cwd.as_deref()),
                    plan_modes: if raw == PLAN_TOOL {
                        PLAN_MODES.to_vec()
                    } else {
                        Vec::new()
                    },
                    risk: super::risk::Risk::Unassessed,
                };
                permission.set_content(&full, complete, Some(full.chars().count()));
                if in_qwen {
                    add(Kind::Permission(permission));
                } else {
                    decoded.permission = Some((session.clone(), request));
                    add(Kind::HeldPermission(permission));
                }
            }
        }
        "PostToolUse" | "PostToolUseFailure" => {
            decoded.qwen = Some(Fact::Tool);
            // The tool ran or failed: its request, if any, was answered, here or in Qwen Code.
            add(Kind::PermissionSettled(None));
            if !in_qwen {
                add(Kind::ToolFinished {
                    id: call,
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    name: tool,
                    failed: event == "PostToolUseFailure",
                    started: None,
                });
            }
        }
        "Notification" => match str_of(json.get("notification_type")) {
            Some("idle_prompt") => {
                decoded.qwen = Some(Fact::Idle);
                add(Kind::Stopped {
                    last_text: None,
                    failed: false,
                });
            }
            Some("permission_prompt") => {
                // Qwen Code's own dialog is up: one the island let go, or one it shows a card for.
                decoded.qwen = Some(Fact::Asked);
                add(Kind::Question);
            }
            _ => {}
        },
        "Stop" | "StopFailure" => {
            decoded.qwen = Some(Fact::Stopped);
            add(Kind::Stopped {
                last_text: policy
                    .previews
                    .then(|| reply_preview(json.get("last_assistant_message")))
                    .flatten(),
                failed: event == "StopFailure",
            });
        }
        _ => {}
    }
    decoded.events = events;
}

// MARK: MiniMax Code CLI

/// MiniMax Code CLI's hooks (AgentHookMessage.minimax), in Claude Code's
/// format with MiniMax's own tools. A tool's permission hook runs before
/// MiniMax's dialog shows and is held for the island. A question (`ask_user`)
/// and a plan review (`ExitPlanMode`) run no permission hook: both their tool
/// hooks come at once, the result saying MiniMax waits on the person and
/// naming the request, and `Stop` follows while its dialog is up. With
/// programmatic tool calls on, `run_code` runs the tools a program calls,
/// each with hooks of its own: only those are listed.
fn minimax(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    use super::minimax::{PROGRAM_TOOL, QUESTION_TOOL, asked_in_dialog, claude_input};
    let Some(session) = text(json, "session_id") else {
        return;
    };
    let cwd = text(json, "cwd");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Minimax,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("tool_name")).unwrap_or("").to_owned();
    let tool = name(Provider::Minimax, &raw);
    let input = claude_input(&raw, &arguments(json.get("tool_input")));
    let call = text(json, "tool_use_id");
    let dialog = asked_in_dialog(&raw);
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => {
            add(Kind::Started);
            if let Some(model) = text(json, "model") {
                add(Kind::Model(model));
            }
        }
        "SessionEnd" => add(Kind::Ended),
        "UserPromptSubmit" => {
            let prompt = str_of(json.get("prompt")).unwrap_or("");
            if !prompt.is_empty() {
                add(Kind::Prompt(
                    policy
                        .previews
                        .then(|| reply_preview(json.get("prompt")))
                        .flatten(),
                ));
                if let Some(model) = text(json, "model") {
                    add(Kind::Model(model));
                }
            }
        }
        "PreToolUse" if !dialog && raw != PROGRAM_TOOL => {
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(call) = &call {
                use_.id = call.clone();
            }
            add(Kind::ToolStarted(use_));
        }
        "PermissionRequest" if !dialog => {
            let request = format!("{:x}", rand_id());
            // Read as Claude Code's, whatever the previews: the person decides on it.
            let full = tool_summary::permission_detail(&tool, &input);
            let complete = tool != "Bash"
                || input
                    .get("command")
                    .and_then(Value::as_str)
                    .is_some_and(|s| !s.is_empty());
            let shown = if tool.is_empty() {
                "Tool"
            } else {
                tool.as_str()
            };
            let mut permission = Permission::new(
                &request,
                shown,
                tool_summary::summary(&tool, &input).as_deref(),
                false,
                now,
            );
            permission.input_key = Some(tool_summary::input_key(&tool, &input));
            permission.diffs = file_diff::diffs(&tool, &input, cwd.as_deref());
            permission.set_content(&full, complete, Some(full.chars().count()));
            decoded.permission = Some((session.clone(), request));
            add(Kind::HeldPermission(permission));
        }
        "PostToolUse" if dialog => {
            let response = json.get("tool_response");
            if let Some(request) = super::minimax::wait_id(response) {
                let asked = if raw == QUESTION_TOOL {
                    super::minimax::asked_questions(
                        &arguments(json.get("tool_input")),
                        &request,
                        now,
                    )
                } else {
                    let plan = response
                        .and_then(|r| r.pointer("/details/planPath"))
                        .and_then(Value::as_str);
                    Some(super::minimax::asked_plan(
                        plan,
                        &request,
                        cwd.as_deref(),
                        now,
                    ))
                };
                decoded.wait_id = Some(request);
                match asked {
                    Some(asked) => add(Kind::Permission(asked)),
                    None => add(Kind::Question),
                }
            }
        }
        "PostToolUse" => {
            // The tool ran: its request, if any, was answered, here or in MiniMax.
            add(Kind::PermissionSettled(None));
            if raw != PROGRAM_TOOL {
                add(Kind::ToolFinished {
                    id: call,
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    name: tool.clone(),
                    failed: super::minimax::failed(json.get("tool_response")),
                    started: None,
                });
            }
        }
        "Stop" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| reply_preview(json.get("last_assistant_message")))
                .flatten(),
            failed: false,
        }),
        _ => {}
    }
    decoded.events = events;
}

// MARK: CodeBuddy

/// CodeBuddy's hooks (AgentHookMessage.codebuddy), in Claude Code's format
/// with Claude Code's tools, from CodeBuddy Code and the IDE's agent alike,
/// which `client` tells apart. A tool's permission hook runs before CodeBuddy
/// Code's dialog shows and is held for the island; a question or a plan is
/// only told by a `permission_prompt` note, and read from the transcript
/// (`codebuddy::asked`). Its own tools' hooks come once they were answered.
fn codebuddy(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    use super::codebuddy::{CLI_CLIENT, asked_in_dialog, model_name, noted_tool};
    let Some(session) = text(json, "session_id") else {
        return;
    };
    // The IDE's tool hooks name its extension host's folder, the root: no folder at all.
    let cwd = text(json, "cwd").filter(|c| c != "/");
    decoded.transcript = text(json, "transcript_path");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Codebuddy,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let client = text(json, "client");
    if let Some(client) = &client {
        add(Kind::Client(client.clone()));
    }
    let raw = str_of(json.get("tool_name")).unwrap_or("").to_owned();
    let input = arguments(json.get("tool_input"));
    let call = text(json, "tool_use_id").or_else(|| text(json, "call_id"));
    let in_dialog = asked_in_dialog(&raw);
    let editor = client.as_deref().is_some_and(|c| c != CLI_CLIENT);
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    // The IDE's question: shown and returned at once, then answered in the IDE as the next prompt.
    if editor
        && super::codebuddy::ide_question(&raw)
        && matches!(event.as_str(), "PreToolUse" | "PostToolUse")
    {
        add(Kind::Question);
        decoded.events = events;
        return;
    }
    match event.as_str() {
        "SessionStart" => {
            add(Kind::Started);
            if let Some(model) = text(json, "model") {
                add(Kind::Model(model_name(&model)));
            }
        }
        "SessionEnd" => add(Kind::Ended),
        "UserPromptSubmit" => {
            let prompt = str_of(json.get("prompt")).unwrap_or("");
            if !prompt.is_empty() {
                add(Kind::Prompt(
                    policy
                        .previews
                        .then(|| reply_preview(json.get("prompt")))
                        .flatten(),
                ));
                if let Some(model) = text(json, "model") {
                    add(Kind::Model(model_name(&model)));
                }
            }
        }
        // A question or a plan was answered already: its card went with it.
        "PreToolUse" if !in_dialog => {
            let mut use_ = tool_use(&raw, &input, now, policy);
            if let Some(call) = &call {
                use_.id = call.clone();
            }
            add(Kind::ToolStarted(use_));
        }
        "PermissionRequest" if !in_dialog => {
            let request = format!("{:x}", rand_id());
            // Claude Code's tools: the request reads as Claude Code's, whatever the previews.
            let full = tool_summary::permission_detail(&raw, &input);
            let complete = raw != "Bash"
                || input
                    .get("command")
                    .and_then(Value::as_str)
                    .is_some_and(|s| !s.is_empty());
            let tool = if raw.is_empty() { "Tool" } else { raw.as_str() };
            let mut permission = Permission::new(
                &request,
                tool,
                tool_summary::summary(&raw, &input).as_deref(),
                false,
                now,
            );
            permission.input_key = Some(tool_summary::input_key(&raw, &input));
            permission.diffs = file_diff::diffs(&raw, &input, cwd.as_deref());
            permission.set_content(&full, complete, Some(full.chars().count()));
            decoded.permission = Some((session.clone(), request));
            add(Kind::HeldPermission(permission));
        }
        "PostToolUse" | "PostToolUseFailure" => {
            // The tool ran or failed: its request, if any, was answered, here or in CodeBuddy.
            add(Kind::PermissionSettled(None));
            if !in_dialog {
                add(Kind::ToolFinished {
                    id: call,
                    input_key: Some(tool_summary::input_key(&raw, &input)),
                    name: raw.clone(),
                    failed: event == "PostToolUseFailure",
                    started: None,
                });
            }
        }
        "Notification" if str_of(json.get("notification_type")) == Some("permission_prompt") => {
            // CodeBuddy Code's own dialog is up: a question or plan the island
            // reads from the transcript, or a tool's the island let go. The
            // IDE's is answered in the IDE.
            if let Some(tool) = noted_tool(str_of(json.get("message")))
                && asked_in_dialog(&tool)
                && client.as_deref().is_none_or(|c| c == CLI_CLIENT)
            {
                decoded.dialog_tool = Some(tool);
            }
            add(Kind::Question);
        }
        "Stop" | "StopFailure" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| reply_preview(json.get("last_assistant_message")))
                .flatten(),
            failed: event == "StopFailure",
        }),
        _ => {}
    }
    decoded.events = events;
}

// MARK: Qoder

/// Qoder's hooks (docs.qoder.com/cli/hooks-reference), in Claude Code's
/// format with Claude Code's tools, from Qoder CLI and the Qoder IDE's
/// agent alike (AgentHookMessage.qoder). Its permission hook runs while its
/// own dialog is up and is held for the island; Qoder stops it when the
/// person answers there. A question is a permission for `AskUserQuestion`,
/// answered with its input and the answers in it; a plan's, for
/// `ExitPlanMode`, carries nothing, so its text comes from the plan file
/// Qoder wrote. A request the person turns down or cancels in Qoder brings
/// no tool hook, only the turn's `Stop`. The IDE's agent waits for its
/// permission hook but takes no decision from it, so what it asks isn't
/// held: the session waits on the person, in the IDE.
fn qoder(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    use super::qoder::{PLAN_TOOL, QUESTION_TOOL, model_name, plan_text};
    let Some(session) = text(json, "session_id") else {
        return;
    };
    let cwd = text(json, "cwd");
    decoded.transcript = text(json, "transcript_path");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Qoder,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let ide = super::qoder::from_ide(json);
    if ide {
        add(Kind::Client(super::qoder::IDE_CLIENT.to_owned()));
    }
    let tool = name(Provider::Qoder, str_of(json.get("tool_name")).unwrap_or(""));
    let input = arguments(json.get("tool_input"));
    let call = text(json, "tool_use_id");
    let asks = tool == QUESTION_TOOL;
    let plan = tool == PLAN_TOOL;
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => add(Kind::Started),
        // Nothing after it: the session is gone.
        "SessionEnd" => {
            add(Kind::Ended);
            decoded.events = events;
            return;
        }
        "UserPromptSubmit" => {
            if str_of(json.get("prompt")).is_some_and(|p| !p.is_empty()) {
                add(Kind::Prompt(
                    policy
                        .previews
                        .then(|| reply_preview(json.get("prompt")))
                        .flatten(),
                ));
            }
        }
        // A question or a plan is told by its permission request.
        "PreToolUse" if asks || plan => {}
        "PreToolUse" => {
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(call) = &call {
                use_.id = call.clone();
            }
            add(Kind::ToolStarted(use_));
        }
        // The IDE shows its own dialog once the hook is done: let it go at once.
        "PermissionRequest" if ide => add(Kind::Question),
        "PermissionRequest" => {
            let request = format!("{:x}", rand_id());
            let questions = if asks {
                Question::questions_in(&input).unwrap_or_default()
            } else {
                Vec::new()
            };
            // A question the island can't show is answered in Qoder.
            if asks && questions.is_empty() {
                add(Kind::Question);
            } else {
                decoded.permission = Some((session.clone(), request.clone()));
                if asks {
                    decoded.input = Some(input.clone());
                }
                let mut shown = input.clone();
                if plan
                    && shown
                        .get("plan")
                        .and_then(Value::as_str)
                        .is_none_or(str::is_empty)
                    && let Some(text) =
                        plan_text(decoded.transcript.as_deref(), std::time::SystemTime::now())
                {
                    shown.insert("plan".into(), Value::String(text));
                }
                if !asks
                    && !plan
                    && let Some(rules) = json
                        .get("permission_suggestions")
                        .filter(|s| s.as_array().is_some_and(|a| !a.is_empty()))
                {
                    decoded.suggestions = Some(rules.clone());
                }
                // Claude Code's tools: the request reads as Claude Code's, whatever the previews.
                let full = tool_summary::permission_detail(&tool, &shown);
                let complete = tool != "Bash"
                    || input
                        .get("command")
                        .and_then(Value::as_str)
                        .is_some_and(|s| !s.is_empty());
                let summary = questions
                    .first()
                    .map(|q| tool_summary::clip(&q.question))
                    .or_else(|| tool_summary::summary(&tool, &shown));
                let mut permission = Permission::new(
                    &request,
                    if tool.is_empty() { "Tool" } else { &tool },
                    summary.as_deref(),
                    decoded.suggestions.is_some(),
                    now,
                );
                permission.input_key = Some(tool_summary::input_key(&tool, &shown));
                permission.questions = questions;
                permission.diffs = file_diff::diffs(&tool, &shown, cwd.as_deref());
                permission.set_content(&full, complete, Some(full.chars().count()));
                add(Kind::HeldPermission(permission));
            }
        }
        // Its request, if any, was answered already: by the island, or in
        // Qoder, which then stopped the hook. Another tool running beside it
        // says nothing of a request still held.
        "PostToolUse" | "PostToolUseFailure" if asks || plan => {}
        "PostToolUse" | "PostToolUseFailure" => add(Kind::ToolFinished {
            id: call,
            input_key: Some(tool_summary::input_key(&tool, &input)),
            name: tool.clone(),
            failed: event == "PostToolUseFailure",
            started: None,
        }),
        "Stop" | "StopFailure" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| reply_preview(json.get("last_assistant_message")))
                .flatten(),
            failed: event == "StopFailure",
        }),
        _ => {}
    }
    if let Some(model) = text(json, "model") {
        add(Kind::Model(model_name(&model)));
    }
    decoded.events = events;
}

// MARK: Trae

/// The TRAE IDE's hooks (#317, AgentHookMessage.trae), Claude Code's events
/// with Trae's own tool names, from its editor panel, SOLO and its Agent
/// window alike. They carry no model and no transcript; Trae asks in its own
/// window and a `Notification` only says it waits (`permission_prompt`,
/// `ask_user_question`), so the session waits there.
fn trae(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "session_id") else {
        return Vec::new();
    };
    // A task with no folder of its own names Trae's workspace root.
    let cwd = text(json, "cwd").or_else(|| {
        json.get("workspace_roots")
            .and_then(Value::as_array)
            .and_then(|roots| roots.first())
            .and_then(Value::as_str)
            .filter(|r| !r.is_empty())
            .map(str::to_owned)
    });
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Trae,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let tool = name(Provider::Trae, str_of(json.get("tool_name")).unwrap_or(""));
    let input = arguments(json.get("tool_input"));
    let call = text(json, "tool_use_id");
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => add(Kind::Started),
        "UserPromptSubmit" => {
            if str_of(json.get("prompt")).is_some_and(|p| !p.is_empty()) {
                add(Kind::Prompt(
                    policy
                        .previews
                        .then(|| reply_preview(json.get("prompt")))
                        .flatten(),
                ));
            }
        }
        "PreToolUse" => {
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(call) = &call {
                use_.id = call.clone();
            }
            add(Kind::ToolStarted(use_));
        }
        "PostToolUse" | "PostToolUseFailure" => add(Kind::ToolFinished {
            id: call,
            input_key: Some(tool_summary::input_key(&tool, &input)),
            name: tool.clone(),
            failed: event == "PostToolUseFailure",
            started: None,
        }),
        "Stop" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| reply_preview(json.get("last_assistant_message")))
                .flatten(),
            failed: false,
        }),
        // Trae waits on the person in its own window; its idle note follows `Stop`.
        "Notification"
            if matches!(
                str_of(json.get("notification_type")),
                Some("permission_prompt" | "ask_user_question")
            ) =>
        {
            add(Kind::Question)
        }
        _ => {}
    }
    events
}

/// TRAE CLI's hooks (#317, AgentHookMessage.traecli): Claude Code's events
/// and tools, every event with its model and transcript. Its permission hook
/// is held before its own dialog shows; a question or a plan reaches only
/// `PreToolUse`, then waits in its terminal, so it is shown from the tool's
/// input and answered there. `Interrupt` ends a turn the person stopped with
/// Escape.
fn traecli(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    use super::trae::{PLAN_TOOL, QUESTION_TOOL};
    let Some(session) = text(json, "session_id") else {
        return;
    };
    let cwd = text(json, "cwd");
    decoded.transcript = text(json, "transcript_path");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Traecli,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let tool = name(
        Provider::Traecli,
        str_of(json.get("tool_name")).unwrap_or(""),
    );
    let input = arguments(json.get("tool_input"));
    let call = text(json, "tool_use_id");
    let dialog = tool == QUESTION_TOOL || tool == PLAN_TOOL;
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => add(Kind::Started),
        // Nothing after it: the session is gone.
        "SessionEnd" => {
            add(Kind::Ended);
            decoded.events = events;
            return;
        }
        "UserPromptSubmit" => {
            if str_of(json.get("prompt")).is_none_or(str::is_empty) {
                decoded.events = events;
                return;
            }
            add(Kind::Prompt(
                policy
                    .previews
                    .then(|| reply_preview(json.get("prompt")))
                    .flatten(),
            ));
        }
        // Its dialog takes no answer from a hook: shown here, answered in TRAE CLI.
        "PreToolUse" if dialog => {
            match super::trae::dialog(&tool, &input, call.as_deref(), cwd.as_deref(), now) {
                Some(asked) => add(Kind::Permission(asked)),
                None => add(Kind::Question),
            }
        }
        "PreToolUse" => {
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(call) = &call {
                use_.id = call.clone();
            }
            add(Kind::ToolStarted(use_));
        }
        "PermissionRequest" => {
            let request = format!("{:x}", rand_id());
            // Claude Code's tools: the request reads as Claude Code's, whatever the previews.
            let full = tool_summary::permission_detail(&tool, &input);
            let complete = tool != "Bash"
                || input
                    .get("command")
                    .and_then(Value::as_str)
                    .is_some_and(|s| !s.is_empty());
            let mut permission = Permission::new(
                &request,
                if tool.is_empty() { "Tool" } else { &tool },
                tool_summary::summary(&tool, &input).as_deref(),
                false,
                now,
            );
            permission.input_key = Some(tool_summary::input_key(&tool, &input));
            permission.diffs = file_diff::diffs(&tool, &input, cwd.as_deref());
            permission.set_content(&full, complete, Some(full.chars().count()));
            decoded.permission = Some((session.clone(), request));
            add(Kind::HeldPermission(permission));
        }
        // Answered in its terminal.
        "PostToolUse" | "PostToolUseFailure" if dialog => add(Kind::PermissionSettled(call)),
        "PostToolUse" | "PostToolUseFailure" => add(Kind::ToolFinished {
            id: call,
            input_key: Some(tool_summary::input_key(&tool, &input)),
            name: tool.clone(),
            failed: event == "PostToolUseFailure",
            started: None,
        }),
        "Stop" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| reply_preview(json.get("last_assistant_message")))
                .flatten(),
            failed: false,
        }),
        "Interrupt" => add(Kind::Stopped {
            last_text: None,
            failed: false,
        }),
        _ => {}
    }
    if let Some(model) = text(json, "model") {
        add(Kind::Model(model));
    }
    decoded.events = events;
}

// MARK: Kiro CLI

/// Kiro CLI's hooks (kiro.dev/docs/hooks/types): Claude Code's fields, with
/// the session's id, folder and event, its tools under Kiro's own names and
/// arguments, read as Claude Code's (`kiro::claude_input`). No event names a
/// tool call, so a tool ends the one of its kind that started last. Its
/// permission hook runs before its dialog shows and is held for the island.
/// Escape at its dialog cancels the turn with no `Stop`: the tool's result
/// says so, and ends the turn.
fn kiro(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    let Some(session) = text(json, "session_id") else {
        return;
    };
    let cwd = text(json, "cwd");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Kiro,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("tool_name")).unwrap_or("");
    let tool = name(Provider::Kiro, raw);
    let input = super::kiro::claude_input(raw, &arguments(json.get("tool_input")));
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => add(Kind::Started),
        "SessionEnd" => add(Kind::Ended),
        "UserPromptSubmit" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        "PreToolUse" => add(Kind::ToolStarted(tool_use(&tool, &input, now, policy))),
        "PermissionRequest" => {
            let request = format!("{:x}", rand_id());
            // Read as Claude Code's, whatever the previews: the person decides on it.
            let full = tool_summary::permission_detail(&tool, &input);
            let complete = tool != "Bash"
                || input
                    .get("command")
                    .and_then(Value::as_str)
                    .is_some_and(|s| !s.is_empty());
            let mut permission = Permission {
                request_id: request.clone(),
                tool: if tool.is_empty() {
                    "Tool".to_owned()
                } else {
                    tool.clone()
                },
                summary: tool_summary::summary(&tool, &input),
                detail: String::new(),
                content: None,
                offers_always: false,
                since: now,
                tool_id: None,
                input_key: Some(tool_summary::input_key(&tool, &input)),
                questions: Vec::new(),
                diffs: file_diff::diffs(&tool, &input, cwd.as_deref()),
                plan_modes: Vec::new(),
                risk: super::risk::Risk::Unassessed,
            };
            permission.set_content(&full, complete, Some(full.chars().count()));
            decoded.permission = Some((session.clone(), request));
            add(Kind::HeldPermission(permission));
        }
        "PostToolUse" => {
            // The tool ran, or its dialog was answered: here or in Kiro.
            add(Kind::PermissionSettled(None));
            let cancelled = super::kiro::cancelled(json.get("tool_response"));
            add(Kind::ToolFinished {
                id: None,
                input_key: Some(tool_summary::input_key(&tool, &input)),
                name: tool,
                failed: cancelled,
                started: None,
            });
            if cancelled {
                add(Kind::Stopped {
                    last_text: None,
                    failed: false,
                });
            }
        }
        // Kiro's Stop carries no reply: its session's log holds it (service).
        "Stop" => add(Kind::Stopped {
            last_text: None,
            failed: false,
        }),
        _ => {}
    }
    decoded.events = events;
}

// MARK: Grok CLI

/// Grok CLI's hooks (xAI's Grok Build, user guide "Hooks"): camelCase input
/// with snake_case event names. A permission is told in two steps, the
/// tool's `PreToolUse` and then a `permission_prompt` notification with no
/// tool in it; the island answers it with the keys of Grok's prompt. A
/// question is a tool of its own, answered with the keys of its card, or in
/// Grok when the island can't read it. A turn ends with
/// `Stop`, or without a done with `StopFailure` or `StopCancelled`; the
/// `Stop` Grok runs as it shuts down ends nothing.
fn grok(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "sessionId") else {
        return vec![];
    };
    let cwd = text(json, "cwd").or_else(|| text(json, "workspaceRoot"));
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Grok,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("toolName")).unwrap_or("");
    let tool = name(Provider::Grok, raw);
    let input = arguments(json.get("toolInput"));
    let event = text(json, "hookEventName").unwrap_or_else(|| hook.to_owned());
    // Before the event itself, so an ask is judged by the mode it came in.
    if matches!(
        event.as_str(),
        "session_start"
            | "SessionStart"
            | "user_prompt_submit"
            | "UserPromptSubmit"
            | "pre_tool_use"
            | "PreToolUse"
    ) && let Some(mode) = text(json, "permissionMode")
    {
        add(Kind::NoAsk(super::grok::is_auto(Some(&mode))));
    }
    match event.as_str() {
        "session_start" | "SessionStart" => {
            add(Kind::Started);
            if let Some(model) = text(json, "modelId") {
                add(Kind::Model(model));
            }
        }
        "session_end" | "SessionEnd" => add(Kind::Ended),
        "user_prompt_submit" | "UserPromptSubmit" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        "pre_tool_use" | "PreToolUse" if raw == super::grok::QUESTION_TOOL => {
            let call = text(json, "toolUseId").unwrap_or_else(|| format!("{:x}", rand_id()));
            add(match super::grok::question(&call, &input, now) {
                Some(asked) => Kind::Permission(asked),
                None => Kind::Question,
            });
        }
        "pre_tool_use" | "PreToolUse" => {
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(id) = text(json, "toolUseId") {
                use_.id = id;
            }
            add(Kind::ToolStarted(use_));
            let truncated = json.get("toolInputTruncated").and_then(Value::as_bool) == Some(true);
            add(Kind::MayAsk(grok_ask(
                &tool,
                &input,
                cwd.as_deref(),
                truncated,
                now,
            )));
        }
        "post_tool_use" | "PostToolUse" | "post_tool_use_failure" | "PostToolUseFailure" => {
            // A tool that ran or failed was let through, here or in Grok.
            add(Kind::PermissionSettled(None));
            if raw == super::grok::TODO_TOOL
                && let Some(tasks) = super::grok::tasks(json.get("toolResult"), policy.previews)
            {
                add(Kind::Tasks(tasks));
            }
            if raw != super::grok::QUESTION_TOOL {
                add(Kind::ToolFinished {
                    id: text(json, "toolUseId"),
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    name: tool,
                    failed: matches!(
                        event.as_str(),
                        "post_tool_use_failure" | "PostToolUseFailure"
                    ) || super::grok::command_failed(json.get("toolResult")),
                    started: None,
                });
            }
        }
        "permission_denied" | "PermissionDenied" => add(Kind::PermissionSettled(None)),
        "notification" | "Notification" => match text(json, "notificationType").as_deref() {
            // Filled in from the tool the session's last PreToolUse named.
            Some("permission_prompt") => add(Kind::Permission(Permission::new(
                &format!("{:x}", rand_id()),
                "",
                None,
                false,
                now,
            ))),
            Some("elicitation_dialog") => add(Kind::Question),
            _ => {}
        },
        "stop" | "Stop" if text(json, "reason").as_deref() == Some("shutdown") => {}
        "stop" | "Stop" => add(Kind::Stopped {
            last_text: policy
                .previews
                .then(|| reply_preview(json.get("lastAssistantMessage")))
                .flatten(),
            failed: false,
        }),
        // Interrupted, refused or failed: the turn ends, with nothing done.
        "stop_failure" | "StopFailure" | "stop_cancelled" | "StopCancelled" => {
            add(Kind::Stopped {
                last_text: None,
                failed: true,
            });
            // Only an error is a failure; a turn the person cancelled is not.
            if matches!(event.as_str(), "stop_failure" | "StopFailure") {
                add(Kind::Failed {
                    rate_limited: text(json, "error").as_deref() == Some("rate_limit"),
                });
            }
        }
        _ => {}
    }
    events
}

// MARK: Kimi Code

/// Kimi Code's hooks (docs/en/customization/hooks.md in MoonshotAI/kimi-code,
/// AgentHookMessage.kimi): snake_case input with the session's id, folder
/// and the client it runs in. A request is told by `PermissionRequest`, its
/// tool and input in it, and answered where Kimi shows it or by the island
/// (`kimi::keys`, `kimi::answer`); `PermissionResult` tells it was. A
/// question is told only by its tool's `PreToolUse`.
fn kimi(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    use super::kimi::{KAP_CLIENT, PLAN_TOOL, QUESTION_TOOL, VSCODE_CLIENT};
    let Some(session) = text(json, "session_id") else {
        return Vec::new();
    };
    let cwd = text(json, "cwd");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Kimi,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("tool_name")).unwrap_or("");
    let tool = name(Provider::Kimi, raw);
    let input = arguments(json.get("tool_input"));
    let call = text(json, "tool_call_id");
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match text(json, "client_type").as_deref() {
        Some("kimi_code_vscode") => add(Kind::Client(VSCODE_CLIENT.into())),
        Some("kimi_code_desktop") => add(Kind::Client(KAP_CLIENT.into())),
        _ => {}
    }
    if policy.previews
        && let Some(title) = text(json, "session_title")
    {
        add(Kind::Title(title));
    }
    match event.as_str() {
        "SessionStart" => {
            add(Kind::Started);
            if let Some(model) = text(json, "model") {
                add(Kind::Model(super::kimi::model_name(&model)));
            }
        }
        "SessionEnd" => add(Kind::Ended),
        "UserPromptSubmit" => {
            let prompt: String = json
                .get("prompt")
                .and_then(Value::as_array)
                .map(|parts| {
                    parts
                        .iter()
                        .filter(|p| p["type"].as_str() == Some("text"))
                        .filter_map(|p| p["text"].as_str())
                        .collect::<Vec<_>>()
                        .join("\n")
                })
                .unwrap_or_default();
            add(Kind::Prompt(
                policy
                    .previews
                    .then(|| reply_preview(Some(&Value::String(prompt))))
                    .flatten(),
            ));
        }
        // A turn a finished background task or a schedule began.
        "TurnStarted" => add(Kind::Working),
        "PreToolUse" => {
            if raw == QUESTION_TOOL {
                match call
                    .as_deref()
                    .and_then(|c| super::kimi::question(c, &input, now))
                {
                    Some(question) => add(Kind::Permission(question)),
                    None => add(Kind::Question),
                }
            } else if raw != PLAN_TOOL {
                // A plan is told by its permission request.
                let claude_input = super::kimi::claude_input(&input);
                let mut use_ = tool_use(&tool, &claude_input, now, policy);
                if let Some(call) = &call {
                    use_.id = call.clone();
                }
                add(Kind::ToolStarted(use_));
            }
        }
        "PermissionRequest" => {
            if let Some(request) = text(json, "id").or_else(|| call.clone()) {
                add(Kind::Permission(super::kimi::ask(
                    &tool,
                    raw,
                    &request,
                    &input,
                    json.get("display").and_then(Value::as_object),
                    cwd.as_deref(),
                    now,
                )));
            }
        }
        "PermissionResult" => add(Kind::PermissionSettled(text(json, "id").or(call))),
        "PostToolUse" | "PostToolUseFailure" => {
            if raw == QUESTION_TOOL {
                add(Kind::PermissionSettled(call));
            } else if raw != PLAN_TOOL {
                add(Kind::ToolFinished {
                    id: call,
                    input_key: Some(tool_summary::input_key(
                        &tool,
                        &super::kimi::claude_input(&input),
                    )),
                    name: tool,
                    failed: event == "PostToolUseFailure",
                    started: None,
                });
            }
        }
        "Stop" => add(Kind::Stopped {
            last_text: None,
            failed: false,
        }),
        "StopFailure" | "Interrupt" => add(Kind::Stopped {
            last_text: None,
            failed: true,
        }),
        _ => {}
    }
    events
}

// MARK: Factory Droid

/// Factory Droid's hooks (docs.factory.ai, "Hooks"), in Claude Code's format
/// (AgentHookMessage.droid). A call it asks about is told by the tool's
/// `PreToolUse`, then a `permission_prompt` notification with no tool; a
/// question (`AskUser`) the same way with `elicitation_dialog`. The island
/// answers both with keys (`droid::keys`). A turn the person stops ends
/// with `idle_prompt` and no `Stop`.
fn droid(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    use super::droid::{PLAN_TOOL, QUESTION_TOOL};
    let Some(session) = text(json, "session_id") else {
        return;
    };
    let cwd = text(json, "cwd");
    decoded.transcript = text(json, "transcript_path");
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Droid,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    let raw = str_of(json.get("tool_name")).unwrap_or("");
    let tool = name(Provider::Droid, raw);
    let input = arguments(json.get("tool_input"));
    let dialog = raw == QUESTION_TOOL || raw == PLAN_TOOL;
    let event = text(json, "hook_event_name").unwrap_or_else(|| hook.to_owned());
    match event.as_str() {
        "SessionStart" => add(Kind::Started),
        "SessionEnd" => add(Kind::Ended),
        "UserPromptSubmit" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("prompt")))
                .flatten(),
        )),
        "PreToolUse" => {
            if !dialog {
                add(Kind::ToolStarted(tool_use(&tool, &input, now, policy)));
            }
            match super::droid::ask(&tool, raw, &input, cwd.as_deref(), now) {
                Some(ask) => add(Kind::MayAsk(ask)),
                // A question the island can't show is answered in Droid.
                None => add(Kind::Question),
            }
        }
        "PostToolUse" => {
            // A tool that ran was let through, here or in Droid.
            add(Kind::PermissionSettled(None));
            if !dialog {
                add(Kind::ToolFinished {
                    id: None,
                    input_key: Some(tool_summary::input_key(&tool, &input)),
                    name: tool,
                    failed: super::droid::failed(json.get("tool_response")),
                    started: None,
                });
            }
        }
        "Notification" => match text(json, "notification_type").as_deref() {
            // Filled in from what the session's last PreToolUse named.
            Some("permission_prompt" | "elicitation_dialog") => add(Kind::Permission(
                Permission::new(&format!("{:x}", rand_id()), "", None, false, now),
            )),
            // The person stopped the turn: nothing more comes for it.
            Some("idle_prompt") => add(Kind::Stopped {
                last_text: None,
                failed: true,
            }),
            _ => {}
        },
        "Stop" => {
            decoded.reply_id = text(json, "message_id");
            add(Kind::Stopped {
                last_text: None,
                failed: false,
            });
        }
        _ => {}
    }
    decoded.events = events;
}

/// What Grok's prompt would ask about the tool: the whole command or file,
/// as Claude Code's request carries it, since Grok's shell, write and
/// search_replace take Claude Code's arguments. The island allows only what
/// it can show whole (#224).
pub fn grok_ask(
    tool: &str,
    input: &Map<String, Value>,
    cwd: Option<&str>,
    truncated: bool,
    at: Time,
) -> Permission {
    let full = tool_summary::permission_detail(tool, input);
    let complete = !truncated && (tool != "Bash" || text(input, "command").is_some());
    let mut permission = Permission::new(
        &format!("{:x}", rand_id()),
        if tool.is_empty() { "Tool" } else { tool },
        Some(first_line(&full)).filter(|l| !l.is_empty()).as_deref(),
        false,
        at,
    );
    permission.set_content(&full, complete, complete.then(|| full.chars().count()));
    permission.input_key = Some(tool_summary::input_key(tool, input));
    permission.diffs = file_diff::diffs(tool, input, cwd);
    permission
}

/// Grok CLI runs the hooks in Claude Code's settings too, handing them its
/// own input; those are let go, since Grok's sessions come through hooks of
/// their own (#243). Grok's input names the workspace root and its event in
/// camelCase, which no Claude Code hook input does.
pub fn is_grok_payload(data: &[u8]) -> bool {
    if !contains(data, b"\"workspaceRoot\"") || !contains(data, b"\"hookEventName\"") {
        return false;
    }
    serde_json::from_slice::<Value>(data).is_ok_and(|json| {
        json.get("workspaceRoot").is_some()
            && json.get("hookEventName").is_some()
            && json.get("sessionId").is_some()
    })
}

/// The process of a Grok CLI session, from the `active_sessions.json` Grok
/// keeps in its folder (`<GROK_HOME>/sessions/<folder>/<id>/updates.jsonl` is
/// the transcript its hooks name). On Windows Grok runs a hook through
/// `powershell -Command`, which doesn't wait for this app (a windowed
/// program), so the hook's parent is gone by the time the island reads it
/// and the agent can't be found above the hook.
pub fn grok_session_pid(transcript: &Path, session: &str) -> Option<i32> {
    let home = transcript.parent()?.parent()?.parent()?.parent()?;
    let path = home.join("active_sessions.json");
    if std::fs::metadata(&path).ok()?.len() > 1024 * 1024 {
        return None;
    }
    grok_session_pid_in(&std::fs::read(path).ok()?, session)
}

pub fn grok_session_pid_in(data: &[u8], session: &str) -> Option<i32> {
    let list: Vec<Value> = serde_json::from_slice(data).ok()?;
    list.iter()
        .rev()
        .find(|e| e.get("session_id").and_then(Value::as_str) == Some(session))
        .and_then(|e| e.get("pid"))
        .and_then(Value::as_i64)
        .and_then(|p| i32::try_from(p).ok())
        .filter(|p| *p > 0)
}

/// The summary Grok keeps beside the conversation its hooks name
/// (`…/sessions/<folder>/<id>/updates.jsonl`), with the session's model and title.
pub fn grok_summary(transcript: &Path) -> Option<Vec<u8>> {
    let summary = transcript.parent()?.join("summary.json");
    if std::fs::metadata(&summary).ok()?.len() > 1024 * 1024 {
        return None;
    }
    std::fs::read(summary).ok()
}

/// The title of a Grok CLI session, as its `/resume` lists it: the one Grok
/// made or the person gave with `/rename`, else its summary.
pub fn grok_title_in(data: &[u8]) -> Option<String> {
    let json: Value = serde_json::from_slice(data).ok()?;
    ["generated_title", "session_summary"]
        .iter()
        .filter_map(|key| json.get(key).and_then(Value::as_str))
        .map(super::recent::one_line)
        .find(|title| !title.is_empty())
}

pub fn grok_model_in(data: &[u8]) -> Option<String> {
    let json: Value = serde_json::from_slice(data).ok()?;
    json.get("current_model_id")
        .and_then(Value::as_str)
        .filter(|m| !m.trim().is_empty())
        .map(str::to_owned)
}

/// How hard the model thinks, as the session's summary keeps it.
pub fn grok_effort_in(data: &[u8]) -> Option<String> {
    let json: Value = serde_json::from_slice(data).ok()?;
    json.get("reasoning_effort")
        .and_then(Value::as_str)
        .filter(|e| super::background::is_effort(e))
        .map(str::to_owned)
}

// MARK: Google Antigravity

/// Google Antigravity's lifecycle hooks (the hooks.json guide its language
/// server carries), the same in its app, its IDE and `agy`. The input is
/// camelCase, a session is a conversation, and there is no hook for a prompt
/// or a permission: a turn's first model invocation (`invocationNum` 0, with
/// the prompt as `lastUserInput`) opens it, `Stop` ends it, and approvals are
/// asked and answered in Antigravity. A tool Antigravity refused never
/// reports back; `Stop` closes it.
fn antigravity(
    hook: &str,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
) -> Vec<AgentEvent> {
    let Some(session) = text(json, "conversationId") else {
        return vec![];
    };
    let cwd = json
        .get("workspacePaths")
        .and_then(Value::as_array)
        .and_then(|paths| {
            paths
                .iter()
                .filter_map(Value::as_str)
                .find(|p| !p.is_empty())
        })
        .map(str::to_owned)
        .or_else(|| text(json, "cwd"));
    let mut events = Vec::new();
    let mut add = |kind| {
        events.push(AgentEvent {
            provider: Provider::Antigravity,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date: now,
            kind,
        })
    };
    if let Some(model) = text(json, "modelName").filter(|m| !m.eq_ignore_ascii_case("auto")) {
        add(Kind::Model(model));
    }
    // A tool's hooks share the step it runs as, which ties the two together.
    let step = json
        .get("stepIdx")
        .and_then(Value::as_i64)
        .map(|i| format!("step-{i}"));
    match hook {
        "PreInvocation" if json.get("invocationNum").and_then(Value::as_i64) == Some(0) => {
            add(Kind::Prompt(
                policy
                    .previews
                    .then(|| reply_preview(json.get("lastUserInput")))
                    .flatten(),
            ))
        }
        "PreInvocation" => add(Kind::Working),
        "PreToolUse" => {
            let call = json.get("toolCall");
            let tool = name(
                Provider::Antigravity,
                str_of(call.and_then(|c| c.get("name"))).unwrap_or(""),
            );
            let input = antigravity_input(&arguments(call.and_then(|c| c.get("args"))));
            let mut use_ = tool_use(&tool, &input, now, policy);
            if let Some(step) = step {
                use_.id = step;
            }
            add(Kind::ToolStarted(use_));
        }
        // It names the tool too, for a call whose start the island missed.
        "PostToolUse" => add(Kind::ToolFinished {
            id: step,
            name: name(
                Provider::Antigravity,
                str_of(json.get("toolCall").and_then(|c| c.get("name"))).unwrap_or(""),
            ),
            input_key: None,
            failed: text(json, "error").is_some(),
            started: None,
        }),
        // As "NO_TOOL_CALL" for a turn that ended well; a failed one says so.
        "Stop" => add(Kind::Stopped {
            last_text: None,
            failed: str_of(json.get("terminationReason"))
                .is_some_and(|r| r.to_lowercase().contains("error"))
                || text(json, "error").is_some(),
        }),
        _ => {}
    }
    events
}

/// Antigravity's tool arguments under the names Claude Code gives them, so
/// they are summed up alike; its own one-line summary, when it wrote one,
/// comes last.
pub fn antigravity_input(args: &Map<String, Value>) -> Map<String, Value> {
    let mut input = args.clone();
    for (from, to) in [
        ("CommandLine", "command"),
        ("AbsolutePath", "file_path"),
        ("TargetFile", "file_path"),
        ("Path", "file_path"),
        ("Query", "pattern"),
        ("Pattern", "pattern"),
        ("SearchPath", "path"),
        ("DirectoryPath", "path"),
        ("SearchDirectory", "path"),
        ("Url", "url"),
        ("toolSummary", "description"),
    ] {
        if !input.contains_key(to)
            && let Some(value) = args.get(from)
        {
            input.insert(to.to_owned(), value.clone());
        }
    }
    input
}

/// The agent's last reply in an Antigravity conversation, read from the end
/// of the transcript its hooks name (`transcript_full.jsonl`), since the
/// hooks carry none: `PLANNER_RESPONSE` steps hold the model's text, empty on
/// a step that only calls tools (AgentAntigravityLog in
/// AgentHookSupport.swift). Read only with previews on.
pub fn antigravity_last_reply(path: &Path) -> Option<String> {
    antigravity_last(path, "PLANNER_RESPONSE")
        .and_then(|text| super::models::reply(Some(&text), REPLY_LIMIT))
}

fn antigravity_last(path: &Path, kind: &str) -> Option<String> {
    use std::io::{Read, Seek, SeekFrom};
    const TAIL: u64 = 1024 * 1024;
    if !matches!(
        path.file_name().and_then(|n| n.to_str()),
        Some("transcript_full.jsonl" | "transcript.jsonl")
    ) {
        return None;
    }
    let mut file = std::fs::File::open(path).ok()?;
    let size = file.metadata().ok()?.len();
    let start = size.saturating_sub(TAIL);
    file.seek(SeekFrom::Start(start)).ok()?;
    let mut data = Vec::new();
    file.read_to_end(&mut data).ok()?;
    // A cut first line is not a step.
    if start > 0
        && let Some(newline) = data.iter().position(|b| *b == b'\n')
    {
        data.drain(..=newline);
    }
    antigravity_last_in(&data, kind)
}

pub fn antigravity_last_in(data: &[u8], kind: &str) -> Option<String> {
    data.split(|b| *b == b'\n').rev().find_map(|line| {
        let step: Value = serde_json::from_slice(line).ok()?;
        if str_of(step.get("type")) != Some(kind) {
            return None;
        }
        str_of(step.get("content"))
            .filter(|c| !c.trim().is_empty())
            .map(str::to_owned)
    })
}

/// The last reply of a Mistral Vibe session, read from its own log, since
/// its hooks carry none: the newest JSON chunk under `chunks/` that holds
/// history ends on the latest messages (AgentVibeLog in AgentHookSupport.swift).
pub fn vibe_last_reply(folder: &Path) -> Option<String> {
    const CHUNK_LIMIT: u64 = 4 * 1024 * 1024;
    let mut files: Vec<(std::time::SystemTime, PathBuf, u64)> =
        std::fs::read_dir(folder.join("chunks"))
            .ok()?
            .filter_map(Result::ok)
            .filter(|e| e.path().extension().is_some_and(|x| x == "json"))
            .filter_map(|e| {
                let meta = e.metadata().ok()?;
                Some((meta.modified().ok()?, e.path(), meta.len()))
            })
            .collect();
    files.sort_by_key(|a| std::cmp::Reverse(a.0));
    files
        .into_iter()
        .take(6)
        .filter(|(_, _, size)| *size <= CHUNK_LIMIT)
        .filter_map(|(_, path, _)| std::fs::read(path).ok())
        .filter(|data| contains(data, b"\"history\""))
        .find_map(|data| vibe_chunk_reply(&data))
}

pub fn vibe_chunk_reply(data: &[u8]) -> Option<String> {
    let entries: Vec<Value> = serde_json::from_slice(data).ok()?;
    entries.iter().rev().find_map(|entry| {
        if str_of(entry.get("source")) != Some("history")
            || entry.pointer("/message/role").and_then(Value::as_str) != Some("assistant")
        {
            return None;
        }
        let text: Vec<&str> = entry
            .pointer("/message/content")
            .and_then(Value::as_array)?
            .iter()
            .filter(|p| str_of(p.get("type")) == Some("text"))
            .filter_map(|p| str_of(p.get("text")))
            .collect();
        super::models::reply(Some(&text.join("\n")), REPLY_LIMIT)
    })
}

// MARK: OpenCode and Pi

/// What the island keeps as an OpenCode 2 session's client: a session of its
/// background server, which outlives it (#424).
pub const OPENCODE_SERVER_CLIENT: &str = "server";

/// Whether an OpenCode envelope's release is OpenCode 2's or later: one file
/// serves both, and only OpenCode 2's half names its release (#424).
pub fn opencode_served(version: Option<&str>) -> bool {
    let Some(version) = version.filter(|v| !v.is_empty()) else {
        return false;
    };
    let version = version.strip_prefix('v').unwrap_or(version);
    version
        .split('.')
        .next()
        .and_then(|major| major.parse::<u32>().ok())
        .is_some_and(|major| major >= 2)
}

/// An OpenCode 2 session, which lives in OpenCode's background server: the
/// server's pid outlives it and says nothing of where it shows (#424).
pub fn in_opencode_server(entry: &Entry) -> bool {
    entry.provider == Provider::Opencode && entry.client.as_deref() == Some(OPENCODE_SERVER_CLIENT)
}

/// What the island's OpenCode plugin and Pi extension write.
fn plugin(
    provider: Provider,
    json: &Map<String, Value>,
    pid: i32,
    now: Time,
    policy: ContentPolicy,
    decoded: &mut Decoded,
) {
    let kind = str_of(json.get("kind")).unwrap_or("");
    if kind == "listen" {
        decoded.listens = true;
        return;
    }
    let Some(session) = text(json, "session") else {
        return;
    };
    let cwd = text(json, "directory");
    let date = timestamp(json.get("at")).unwrap_or(now);
    let mut add = |kind| {
        decoded.events.push(AgentEvent {
            provider,
            session_id: session.clone(),
            pid,
            cwd: cwd.clone(),
            date,
            kind,
        })
    };
    match kind {
        "created" => add(Kind::Started),
        "deleted" => add(Kind::Ended),
        "prompt" => add(Kind::Prompt(
            policy
                .previews
                .then(|| reply_preview(json.get("text")))
                .flatten(),
        )),
        "status" => match str_of(json.get("status")) {
            Some("busy" | "retry") => add(Kind::Working),
            Some("idle") => add(Kind::Stopped {
                last_text: None,
                failed: false,
            }),
            _ => {}
        },
        "error" => add(Kind::Stopped {
            last_text: None,
            failed: true,
        }),
        "tool" => {
            let tool = name(provider, str_of(json.get("tool")).unwrap_or(""));
            let input = arguments(json.get("input"));
            let call = text(json, "call").unwrap_or_else(|| format!("{:x}", rand_id()));
            match str_of(json.get("status")) {
                Some("running" | "pending") => {
                    let mut tool = tool_use(&tool, &input, date, policy);
                    tool.id = call;
                    add(Kind::ToolStarted(tool));
                }
                Some(status @ ("completed" | "error")) => add(Kind::ToolFinished {
                    id: Some(call),
                    name: tool,
                    input_key: None,
                    failed: status == "error",
                    started: None,
                }),
                _ => {}
            }
        }
        "permission" if provider.plugin_waits_for_answers() => {
            let Some(request) = text(json, "id") else {
                return;
            };
            let tool = name(provider, str_of(json.get("permission")).unwrap_or(""));
            let metadata = json
                .get("metadata")
                .and_then(Value::as_object)
                .cloned()
                .unwrap_or_default();
            let patterns: Vec<String> = json
                .get("patterns")
                .and_then(Value::as_array)
                .map(|a| {
                    a.iter()
                        .filter_map(Value::as_str)
                        .map(str::to_owned)
                        .collect()
                })
                .unwrap_or_default();
            let detail = text(&metadata, "command").unwrap_or_else(|| {
                if patterns.is_empty() {
                    tool_summary::arguments(&metadata)
                } else {
                    patterns.join("\n")
                }
            });
            let always = json
                .get("always")
                .and_then(Value::as_array)
                .is_some_and(|a| a.iter().filter_map(Value::as_str).any(|s| !s.is_empty()));

            decoded.permission = Some((session.clone(), request.clone()));
            let mut permission = waiting_permission(&tool, String::new(), always, date, &request);
            let command = metadata.get("command").and_then(Value::as_str);
            let original_length = metadata
                .get("commandLength")
                .and_then(Value::as_u64)
                .and_then(|n| usize::try_from(n).ok());
            let shell = tool == "Bash" || metadata.contains_key("command");
            let complete_detail = json.get("permissionContentComplete") == Some(&Value::Bool(true))
                && json.get("metadata").is_none_or(Value::is_object)
                && json
                    .get("patterns")
                    .is_none_or(|v| v.as_array().is_some_and(|a| a.iter().all(Value::is_string)))
                && json
                    .get("permissionDetailLength")
                    .is_none_or(|v| v.as_u64() == Some(detail.chars().count() as u64));
            let complete = if shell {
                metadata.get("commandComplete") == Some(&Value::Bool(true))
                    && command.is_some_and(|s| {
                        !s.is_empty() && original_length == Some(s.chars().count())
                    })
            } else {
                complete_detail
            };
            permission.set_content(
                &detail,
                complete,
                if shell {
                    original_length
                } else {
                    json.get("permissionDetailLength")
                        .and_then(Value::as_u64)
                        .and_then(|n| usize::try_from(n).ok())
                        .or_else(|| complete.then(|| detail.chars().count()))
                },
            );
            // A plan's first line is its title, without the heading marks (#323).
            if tool == tool_summary::PLAN_TOOL {
                let mut input = Map::new();
                input.insert("plan".into(), Value::String(detail.clone()));
                permission.summary = tool_summary::summary(&tool, &input);
            }
            if matches!(provider, Provider::Commandcode | Provider::Ohmypi) {
                // Command Code's mod and Oh My Pi's extension send a write's or an edit's
                // arguments under Claude Code's names (#324, #323).
                if let Some(change) = json.get("input").and_then(Value::as_object)
                    && !shell
                {
                    permission.diffs = file_diff::diffs(&tool, change, cwd.as_deref());
                }
            } else if tool == "Edit" && !shell {
                permission.diffs = file_diff::opencode(&metadata);
            }
            add(Kind::Permission(permission));
        }
        "permissionReplied" => add(Kind::PermissionSettled(text(json, "id"))),
        // DeepSeek Harness's questions, held open by its plugin until the island or its Web UI answers (#321);
        // Command Code's, held by its mod until the island answers or lets them go to its dialog (#324);
        // MiMo Code's, held by its plugin until the island or MiMo answers (#322);
        // Kilo Code's, held by its plugin until the island or Kilo answers (#315).
        "ask" if provider.plugin_asks_questions() => {
            let Some(request) = text(json, "id") else {
                return;
            };
            let questions = questions_of(json);
            let Some(first) = questions.first() else {
                return;
            };
            decoded.permission = Some((session.clone(), request.clone()));
            let mut permission =
                waiting_permission(Question::TOOL, String::new(), false, date, &request);
            permission.summary = Some(tool_summary::clip(&first.question));
            permission.questions = questions;
            add(Kind::Permission(permission));
        }
        // Where the person sees a DeepSeek Harness session: its Web UI's page, its app or a terminal;
        // a Kilo Code one: its terminal, its VS Code or JetBrains extension (#315) or Kilo Desktop (#640).
        "client" if matches!(provider, Provider::Deepseek | Provider::Kilo) => {
            if let Some(client) = text(json, "client") {
                add(Kind::Client(client));
            }
        }
        "question" => add(Kind::Question),
        "reply" => {
            if let Some(text) = reply_preview(json.get("text")).filter(|_| policy.previews) {
                add(Kind::Reply(text));
            }
        }
        "message" => {
            if let Some(model) = text(json, "model") {
                add(Kind::Model(model));
            }
            if let (Some(tokens), Some(message)) = (
                json.get("tokens").and_then(Value::as_object),
                text(json, "id"),
            ) {
                let cache = tokens
                    .get("cache")
                    .and_then(Value::as_object)
                    .cloned()
                    .unwrap_or_default();
                let reasoning = number(tokens.get("reasoning"));
                add(Kind::Usage {
                    key: message,
                    tokens: Tokens {
                        input: number(tokens.get("input")),
                        cache_write: number(cache.get("write")),
                        cache_read: number(cache.get("read")),
                        output: number(tokens.get("output")) + reasoning,
                        reasoning,
                    },
                    cost: json.get("cost").and_then(Value::as_f64).unwrap_or(0.0),
                });
            }
        }
        "model" => {
            if let Some(model) = text(json, "model") {
                add(Kind::Model(model));
            }
        }
        "title" => {
            if let Some(title) = reply_preview(json.get("title")).filter(|_| policy.previews) {
                add(Kind::Title(title));
            }
        }
        _ => {}
    }
}

/// What OpenCode's plugin passes on for a decision: once, always, or reject.
pub fn opencode_reply(decision: &super::hook_message::Decision) -> Option<Vec<u8>> {
    use super::hook_message::Decision;
    let reply = match decision {
        Decision::Allow | Decision::ApprovePlan(_) => "once",
        Decision::AllowAlways => "always",
        Decision::Deny => "reject",
        Decision::Answer(_) => return None,
    };
    serde_json::to_vec(&json!({ "reply": reply })).ok()
}

/// A prompt for OpenCode's listening plugin or Pi's extension to send to one of its sessions.
pub fn opencode_prompt(session: &str, text: &str) -> Vec<u8> {
    serde_json::to_vec(&json!({ "prompt": { "session": session, "text": text } }))
        .unwrap_or_default()
}

// MARK: Tools

/// The agents' tools by the names Claude Code gives the same ones.
pub fn name(provider: Provider, tool: &str) -> String {
    let known: &[(&str, &str)] = match provider {
        Provider::Gemini => &[
            ("run_shell_command", "Bash"),
            ("read_file", "Read"),
            ("read_many_files", "Read"),
            ("write_file", "Write"),
            ("replace", "Edit"),
            ("edit", "Edit"),
            ("glob", "Glob"),
            ("search_file_content", "Grep"),
            ("grep_search", "Grep"),
            ("list_directory", "LS"),
            ("web_fetch", "WebFetch"),
            ("google_web_search", "WebSearch"),
            ("save_memory", "Memory"),
            ("write_todos", "TodoWrite"),
            ("exec", "Bash"),
            ("info", "Tool"),
        ],
        Provider::Copilot => &[
            ("bash", "Bash"),
            ("powershell", "PowerShell"),
            ("view", "Read"),
            ("create", "Write"),
            ("edit", "Edit"),
            ("glob", "Glob"),
            ("grep", "Grep"),
            ("web_fetch", "WebFetch"),
            ("task", "Task"),
            ("ask_user", "AskUserQuestion"),
        ],
        Provider::Opencode => &[
            ("bash", "Bash"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("patch", "Edit"),
            ("glob", "Glob"),
            ("grep", "Grep"),
            ("list", "LS"),
            ("webfetch", "WebFetch"),
            ("websearch", "WebSearch"),
            ("task", "Task"),
            ("todowrite", "TodoWrite"),
            ("todoread", "TodoRead"),
            ("external_directory", "Folder"),
            // OpenCode 2's names (#424).
            ("shell", "Bash"),
            ("subagent", "Task"),
            ("question", "AskUserQuestion"),
            ("skill", "Skill"),
        ],
        // MiMo Code is a fork of OpenCode, with a few tools of its own (#322).
        Provider::Mimo => &[
            ("bash", "Bash"),
            ("bash_delete", "Bash"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("multiedit", "Edit"),
            ("patch", "Edit"),
            ("apply_patch", "Edit"),
            ("notebook_edit", "NotebookEdit"),
            ("glob", "Glob"),
            ("grep", "Grep"),
            ("list", "LS"),
            ("webfetch", "WebFetch"),
            ("websearch", "WebSearch"),
            ("codesearch", "WebSearch"),
            ("task", "Task"),
            ("todowrite", "TodoWrite"),
            ("todoread", "TodoRead"),
            ("view_image", "Read"),
            ("question", "AskUserQuestion"),
            ("plan_exit", "ExitPlanMode"),
            ("external_directory", "Folder"),
        ],
        // Kilo Code is a fork of OpenCode too; "plan" is its plan's card, which the plugin asks with (#315).
        Provider::Kilo => &[
            ("bash", "Bash"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("multiedit", "Edit"),
            ("patch", "Edit"),
            ("apply_patch", "Edit"),
            ("glob", "Glob"),
            ("grep", "Grep"),
            ("list", "LS"),
            ("webfetch", "WebFetch"),
            ("websearch", "WebSearch"),
            ("codesearch", "WebSearch"),
            ("task", "Task"),
            ("todowrite", "TodoWrite"),
            ("todoread", "TodoRead"),
            ("question", "AskUserQuestion"),
            ("plan_exit", "ExitPlanMode"),
            ("plan", "ExitPlanMode"),
            ("background_process", "Bash"),
            ("external_directory", "Folder"),
        ],
        Provider::Cursor => &[
            ("Shell", "Bash"),
            ("Read", "Read"),
            ("Write", "Write"),
            ("Edit", "Edit"),
            ("Grep", "Grep"),
            ("Glob", "Glob"),
            ("Task", "Task"),
            ("Delete", "Delete"),
        ],
        Provider::Pi => &[
            ("bash", "Bash"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("grep", "Grep"),
            ("find", "Glob"),
            ("ls", "LS"),
        ],
        // Vibe names a tool with its group, as `file_system.bash`; the last part is matched.
        Provider::Vibe => &[
            ("bash", "Bash"),
            ("process_start", "Bash"),
            ("read_file", "Read"),
            ("write_file", "Write"),
            ("search_replace", "Edit"),
            ("edit_file", "Edit"),
            ("grep", "Grep"),
            ("glob", "Glob"),
            ("list_dir", "LS"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("todo", "TodoWrite"),
            ("agents_spawn", "Task"),
            ("ask_user_question", "AskUserQuestion"),
        ],
        // Kiro's hooks name its tools as below, its shell `execute_pwsh` on Windows.
        Provider::Kiro => &[
            ("execute_bash", "Bash"),
            ("execute_pwsh", "Bash"),
            ("execute_shell", "Bash"),
            ("read_file", "Read"),
            ("fs_read", "Read"),
            ("read_code", "Read"),
            ("fs_write", "Write"),
            ("write_file", "Write"),
            ("str_replace", "Edit"),
            ("replace_text", "Edit"),
            ("append_lines", "Edit"),
            ("edit_code", "Edit"),
            ("grep_search", "Grep"),
            ("file_search", "Glob"),
            ("find_files", "Glob"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("invoke_sub_agent", "Task"),
            ("task_update", "TodoWrite"),
        ],
        Provider::Devin => &[
            ("exec", "Bash"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("apply_patch", "Edit"),
            ("grep", "Grep"),
            ("glob", "Glob"),
            ("webfetch", "WebFetch"),
            ("todo_write", "TodoWrite"),
            ("run_subagent", "Task"),
            ("notebook_read", "Read"),
            ("notebook_edit", "Edit"),
            ("exit_plan_mode", "ExitPlanMode"),
        ],
        // DeepSeek Harness's tools (docs/tool-catalog.md): its shell is `bash`, or `pwsh` on Windows (#321).
        Provider::Deepseek => &[
            ("bash", "Bash"),
            ("pwsh", "PowerShell"),
            ("read", "Read"),
            ("read_image", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("apply_patch", "Edit"),
            ("str_replace_editor", "Edit"),
            ("glob", "Glob"),
            ("grep", "Grep"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("subagent", "Task"),
            ("subagent_fork", "Task"),
            ("todo_write", "TodoWrite"),
            ("job_output", "BashOutput"),
            ("job_kill", "KillShell"),
            ("ask_user_question", "AskUserQuestion"),
            ("exit_plan_mode", "ExitPlanMode"),
        ],
        // Oh My Pi's tools (#323); `plan` is the review of a plan its extension sends.
        Provider::Ohmypi => &[
            ("bash", "Bash"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("ast_edit", "Edit"),
            ("grep", "Grep"),
            ("ast_grep", "Grep"),
            ("glob", "Glob"),
            ("find", "Glob"),
            ("web_search", "WebSearch"),
            ("task", "Task"),
            ("todo", "TodoWrite"),
            ("ask", "AskUserQuestion"),
            ("wait", "BashOutput"),
            ("plan", "ExitPlanMode"),
        ],
        // Command Code's tools (its harness's catalog): `powershell` on Windows (#324).
        Provider::Commandcode => &[
            ("shell_command", "Bash"),
            ("monitor_command", "Bash"),
            ("powershell", "PowerShell"),
            ("shell_output", "BashOutput"),
            ("bash_output", "BashOutput"),
            ("kill_shell", "KillShell"),
            ("task_stop", "KillShell"),
            ("read_file", "Read"),
            ("read_multiple_files", "Read"),
            ("read_directory", "LS"),
            ("write_file", "Write"),
            ("edit_file", "Edit"),
            ("glob", "Glob"),
            ("grep", "Grep"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("agent", "Task"),
            ("explore", "Task"),
            ("todo_write", "TodoWrite"),
            ("ask_user_question", "AskUserQuestion"),
            ("exit_plan_mode", "ExitPlanMode"),
            ("plan_review", "ExitPlanMode"),
            ("enter_plan_mode", "EnterPlanMode"),
        ],
        // Amp's shell is `Bash` or `shell_command`; its edits `edit_file` and `apply_patch`.
        Provider::Amp => &[
            ("shell_command", "Bash"),
            ("async_shell_command", "Bash"),
            ("shell_command_status", "BashOutput"),
            ("shell_command_kill", "KillShell"),
            ("create_file", "Write"),
            ("edit_file", "Edit"),
            ("apply_patch", "Edit"),
            ("delete_file", "Delete"),
            ("glob", "Glob"),
            ("read_web_page", "WebFetch"),
            ("web_search", "WebSearch"),
            ("todo_write", "TodoWrite"),
            ("view_media", "Read"),
        ],
        Provider::Openclaw => &[
            ("exec", "Bash"),
            ("process", "Bash"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("apply_patch", "Edit"),
            ("ls", "LS"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("subagents", "Task"),
        ],
        // ZCode's tools take Claude Code's names; its patch tool is an edit, its subagent a task.
        Provider::Zcode => &[("ApplyPatch", "Edit"), ("Agent", "Task")],
        // Qoder's tools take Claude Code's names; its subagent is a task (#318).
        // So do TRAE CLI's (#317).
        Provider::Qoder | Provider::Traecli => &[("Agent", "Task")],
        // The TRAE IDE's own tools (#317): its shell, its edit, its subagent.
        Provider::Trae => &[
            ("RunCommand", "Bash"),
            ("SearchReplace", "Edit"),
            ("LS", "LS"),
            ("Task", "Task"),
        ],
        Provider::Kimi => &[
            ("FetchURL", "WebFetch"),
            ("TodoList", "TodoWrite"),
            ("Agent", "Task"),
            ("ReadMediaFile", "Read"),
            ("TaskOutput", "BashOutput"),
            ("TaskStop", "KillShell"),
        ],
        Provider::Droid => &[
            ("Execute", "Bash"),
            ("Create", "Write"),
            ("ApplyPatch", "Edit"),
            ("FetchUrl", "WebFetch"),
            ("AskUser", "AskUserQuestion"),
            ("ExitSpecMode", "ExitPlanMode"),
        ],
        Provider::Qwen => &[
            ("run_shell_command", "Bash"),
            ("read_file", "Read"),
            ("write_file", "Write"),
            ("edit", "Edit"),
            ("grep_search", "Grep"),
            ("glob", "Glob"),
            ("list_directory", "LS"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("todo_write", "TodoWrite"),
            ("agent", "Task"),
            ("monitor", "BashOutput"),
            ("notebook_edit", "NotebookEdit"),
            ("ask_user_question", "AskUserQuestion"),
            ("enter_plan_mode", "EnterPlanMode"),
            ("exit_plan_mode", "ExitPlanMode"),
        ],
        Provider::Hermes => &[
            ("terminal", "Bash"),
            ("read_file", "Read"),
            ("write_file", "Write"),
            ("patch", "Edit"),
            ("search_files", "Grep"),
            ("web_search", "WebSearch"),
            ("web_extract", "WebFetch"),
            ("todo", "TodoWrite"),
            ("delegate_task", "Task"),
            ("clarify", "AskUserQuestion"),
            ("process", "BashOutput"),
        ],
        Provider::Grok => &[
            ("run_terminal_command", "Bash"),
            ("read_file", "Read"),
            ("write", "Write"),
            ("search_replace", "Edit"),
            ("list_dir", "LS"),
            ("grep", "Grep"),
            ("todo_write", "TodoWrite"),
            ("spawn_subagent", "Task"),
            ("get_command_or_subagent_output", "BashOutput"),
            ("kill_command_or_subagent", "KillShell"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("ask_user_question", "AskUserQuestion"),
            ("enter_plan_mode", "EnterPlanMode"),
            ("exit_plan_mode", "ExitPlanMode"),
        ],
        Provider::Antigravity => &[
            ("run_command", "Bash"),
            ("command_status", "BashOutput"),
            ("manage_task", "BashOutput"),
            ("send_command_input", "Bash"),
            ("view_file", "Read"),
            ("view_file_outline", "Read"),
            ("view_code_item", "Read"),
            ("write_to_file", "Write"),
            ("replace_file_content", "Edit"),
            ("multi_replace_file_content", "Edit"),
            ("grep_search", "Grep"),
            ("find_by_name", "Glob"),
            ("list_dir", "LS"),
            ("read_url_content", "WebFetch"),
            ("search_web", "WebSearch"),
            // Since app 2.39 / IDE 2.10 / agy 1.5.27 its file tools have
            // these names (antigravity.google/docs/hooks).
            ("read_file", "Read"),
            ("write_file", "Write"),
            ("edit_file", "Edit"),
        ],
        // Codex's hooks name its shell `Bash` already; its patch tool is an edit.
        Provider::Codex => &[
            ("apply_patch", "Edit"),
            ("shell", "Bash"),
            ("local_shell", "Bash"),
            ("exec_command", "Bash"),
            ("update_plan", "TodoWrite"),
            ("view_image", "Read"),
            ("web_search", "WebSearch"),
        ],
        // Goose's own tools come bare; an extension's as `<extension>__<tool>`.
        Provider::Goose => &[
            ("shell", "Bash"),
            ("developer__shell", "Bash"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("tree", "LS"),
            ("read_image", "Read"),
            ("delegate", "Task"),
            ("load_skill", "Skill"),
            ("todo__todo_write", "TodoWrite"),
        ],
        // MiniMax Code CLI's tools, its shell `bash` on Windows too (#320).
        Provider::Minimax => &[
            ("bash", "Bash"),
            ("powershell", "PowerShell"),
            ("read", "Read"),
            ("write", "Write"),
            ("edit", "Edit"),
            ("grep", "Grep"),
            ("glob", "Glob"),
            ("web_fetch", "WebFetch"),
            ("web_search", "WebSearch"),
            ("task", "Task"),
            ("todowrite", "TodoWrite"),
            ("skill", "Skill"),
            ("task_output", "BashOutput"),
            ("task_stop", "KillShell"),
            ("ask_user", "AskUserQuestion"),
        ],
        // CodeBuddy's tools take Claude Code's names (#319).
        Provider::Claude
        | Provider::Cline
        | Provider::Aider
        | Provider::Codebuddy
        | Provider::Custom => &[],
    };
    if let Some((_, name)) = known.iter().find(|(k, _)| *k == tool) {
        return (*name).to_owned();
    }
    if provider == Provider::Vibe
        && !tool.starts_with("mcp_")
        && let Some((_, last)) = tool.rsplit_once('.')
    {
        return self::name(provider, last);
    }
    if let Some(rest) = tool.strip_prefix("MCP:") {
        return rest.to_owned();
    }
    if let Some(rest) = tool.strip_prefix("mcp__") {
        return rest.to_owned();
    }
    let mut chars = tool.chars();
    match chars.next() {
        Some(first) => first.to_uppercase().chain(chars).collect(),
        None => String::new(),
    }
}

/// One line on what a tool works on, from the first field that says.
pub fn summary(tool: &str, input: &Map<String, Value>) -> Option<String> {
    if let Some(claude) = tool_summary::summary(tool, input) {
        return Some(claude);
    }
    for key in [
        "command",
        "file_path",
        "filePath",
        "absolute_path",
        "path",
        "pattern",
        "url",
        "query",
        "description",
    ] {
        let Some(value) = str_of(input.get(key)) else {
            continue;
        };
        let line = value.lines().next().unwrap_or("").trim();
        if line.is_empty() {
            continue;
        }
        let shown = if key.to_lowercase().contains("path") {
            line.rsplit(['/', '\\']).next().unwrap_or(line)
        } else {
            line
        };
        return Some(tool_summary::clip(shown));
    }
    None
}

// MARK: Sessions

#[derive(Clone, Debug)]
pub struct Entry {
    pub provider: Provider,
    pub session_id: String,
    pub pid: i32,
    pub cwd: String,
    pub heard: Time,
    turn_open: bool,
    turn_started: Option<Time>,
    turn_ended: Option<Time>,
    completed: bool,
    acknowledged: Option<Time>,
    tools: Vec<ToolUse>,
    pub permission: Option<Permission>,
    /// What the tool about to run would ask, for an agent that names it
    /// only before it asks (Grok CLI).
    next_ask: Option<Permission>,
    answerable: bool,
    asking: bool,
    model: Option<String>,
    title: Option<String>,
    last_text: Option<String>,
    chat: Vec<ChatMessage>,
    usage: BTreeMap<String, (Tokens, f64)>,
    /// Where the person sees a Hermes session: `cli`, `tui` or `desktop`.
    pub client: Option<String>,
    /// The agent shows its own dialog for `permission` now, which the island
    /// answers with keys (Qwen Code's, once its hook was let go, #239).
    pub in_dialog: bool,
    /// What its turns changed and checked (#404).
    handoff: super::handoff::Ledgers,
    /// When its last turn ended on an error; none once another began.
    failed_at: Option<Time>,
    /// That error was a rate limit: the plan's, once its reading says so.
    rate_limited: bool,
    /// The plan's limit that stopped its last turn (Grok CLI, #602).
    limit: Option<LimitStop>,
    /// The plan was looked at since that turn, and has room.
    plan_has_room: bool,
    /// It runs in its agent's no-ask mode (Grok CLI, #602).
    no_ask: bool,
    effort: Option<String>,
    tasks: Option<TaskProgress>,
}

impl Entry {
    /// Whether the island can answer the request it waits on.
    pub fn answerable(&self) -> bool {
        self.answerable
    }

    fn new(event: &AgentEvent, now: Time) -> Self {
        Entry {
            provider: event.provider,
            session_id: event.session_id.clone(),
            pid: event.pid,
            cwd: event.cwd.clone().unwrap_or_default(),
            heard: now,
            turn_open: false,
            turn_started: None,
            turn_ended: None,
            completed: true,
            acknowledged: None,
            tools: Vec::new(),
            permission: None,
            next_ask: None,
            answerable: false,
            asking: false,
            model: None,
            title: None,
            last_text: None,
            chat: Vec::new(),
            usage: BTreeMap::new(),
            client: None,
            in_dialog: false,
            handoff: Default::default(),
            failed_at: None,
            rate_limited: false,
            limit: None,
            plan_has_room: false,
            no_ask: false,
            effort: None,
            tasks: None,
        }
    }

    /// Its turn just ended on a rate limit, and whether the plan's was it is
    /// being asked: the turn counts as open meanwhile, so its end is told
    /// once, as what it was (#602).
    fn settles(&self, now: Time) -> bool {
        self.awaits_grok_limit(now)
            && !self.plan_has_room
            && self.failed_at.is_some_and(|at| now - at < GROK_LIMIT_HOLD)
    }

    /// Its last turn ended on a rate limit, a moment ago. The plan is read right
    /// after; a window spent long after that turn is not what stopped it.
    fn awaits_grok_limit(&self, now: Time) -> bool {
        self.provider == Provider::Grok
            && self.rate_limited
            && self.limit.is_none()
            && self
                .failed_at
                .is_some_and(|at| now - at <= GROK_LIMIT_LOOKUP)
    }

    /// A new turn leaves the last one's failure behind.
    fn clear_failure(&mut self) {
        self.failed_at = None;
        self.rate_limited = false;
        self.limit = None;
        self.plan_has_room = false;
    }

    pub fn model(&self) -> Option<&str> {
        self.model.as_deref()
    }

    /// Whether the agent waits on a dialog of its own the island shows no card for.
    pub fn is_asking(&self) -> bool {
        self.asking
    }

    pub fn no_ask(&self) -> bool {
        self.no_ask
    }

    pub fn effort(&self) -> Option<&str> {
        self.effort.as_deref()
    }

    pub fn title(&self) -> Option<&str> {
        self.title.as_deref()
    }

    /// When the turn still open started: none once it ended.
    pub fn turn_open_since(&self) -> Option<Time> {
        if self.turn_open {
            self.turn_started
        } else {
            None
        }
    }

    fn open_tool(&self) -> Option<&ToolUse> {
        self.tools.iter().rev().find(|t| t.finished.is_none())
    }

    fn clear_wait(&mut self) {
        self.in_dialog = false;
        self.permission = None;
        self.answerable = false;
        self.asking = false;
    }

    /// An event of a turn the island did not see begin opens it.
    fn open_turn(&mut self, at: Time) {
        if self.turn_open {
            return;
        }
        self.turn_open = true;
        if self.turn_started.is_none() || self.turn_ended.is_some() {
            self.turn_started = Some(at);
        }
        self.turn_ended = None;
        self.completed = false;
        self.clear_failure();
        self.handoff.begin();
    }

    fn append(&mut self, role: ChatRole, text: String, at: Time, id: &mut i64) {
        *id += 1;
        self.chat.push(ChatMessage {
            id: *id,
            role,
            text,
            images: Vec::new(),
            at,
            ends_turn: false,
        });
        if self.chat.len() > CHAT_LENGTH {
            let extra = self.chat.len() - CHAT_LENGTH;
            self.chat.drain(..extra);
        }
    }

    fn trim_tools(&mut self) {
        if self.tools.len() > TIMELINE_LENGTH {
            let extra = self.tools.len() - TIMELINE_LENGTH;
            self.tools.drain(..extra);
        }
    }
}

/// The sessions of the hook agents, kept from their events.
#[derive(Default)]
pub struct Tracker {
    entries: HashMap<String, Entry>,
    phases: HashMap<String, (SessionPhase, Time)>,
    message_id: i64,
}

/// What the tracker needs of the outside world for a snapshot.
pub struct Place {
    pub host: HostKind,
    /// Whether the island can press keys in the host (Grok CLI's prompt, #243).
    pub takes_keys: bool,
    pub accepts_replies: bool,
    pub host_name: Option<String>,
}

impl Tracker {
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn owns(&self, id: &str) -> bool {
        self.entries.contains_key(id)
    }

    pub fn entry(&self, id: &str) -> Option<&Entry> {
        self.entries.get(id)
    }

    pub fn entries(&self) -> impl Iterator<Item = &Entry> {
        self.entries.values()
    }

    pub fn pids(&self) -> Vec<i32> {
        self.entries.values().map(|e| e.pid).collect()
    }

    pub fn ingest(&mut self, event: AgentEvent, now: Time) {
        let id = event.id();
        if event.kind == Kind::Ended {
            self.entries.remove(&id);
            self.phases.remove(&id);
            return;
        }
        let mut message_id = self.message_id;
        let entry = self
            .entries
            .entry(id)
            .or_insert_with(|| Entry::new(&event, now));
        if event.pid > 0 {
            entry.pid = event.pid;
        }
        if let Some(cwd) = event.cwd.as_ref().filter(|c| !c.is_empty()) {
            entry.cwd = cwd.clone();
        }
        entry.heard = now;
        let date = event.date.min(now);
        match event.kind {
            Kind::Started | Kind::Ended => {}
            Kind::Prompt(text) => {
                entry.turn_open = true;
                entry.turn_started = Some(date);
                entry.turn_ended = None;
                entry.completed = false;
                entry.clear_failure();
                entry.handoff.begin();
                entry.clear_wait();
                // A list run to its end belongs to the turns before (#215).
                if entry.tasks.as_ref().is_some_and(TaskProgress::finished) {
                    entry.tasks = None;
                }
                if let Some(text) = text {
                    entry.append(ChatRole::User, text, date, &mut message_id);
                }
            }
            Kind::Working => {
                if !entry.turn_open {
                    entry.turn_open = true;
                    entry.turn_started = Some(date);
                    entry.turn_ended = None;
                    entry.completed = false;
                    entry.clear_failure();
                    entry.handoff.begin();
                }
            }
            Kind::ToolStarted(mut tool) => {
                if !entry.tools.iter().any(|t| t.id == tool.id) {
                    entry.open_turn(date);
                    // A tool that runs was allowed, wherever.
                    if !entry.answerable {
                        entry.clear_wait();
                    }
                    if let Some(seen) = tool.handoff.take() {
                        entry.handoff.started(&tool.id, *seen);
                    }
                    entry.tools.push(tool);
                    entry.trim_tools();
                }
            }
            Kind::ToolFinished {
                id,
                name,
                input_key,
                failed,
                started,
            } => {
                entry.next_ask = None;
                entry.open_turn(date);
                // TRAE CLI's request once let go is answered in its dialog: its tool running says yes (#317).
                if !entry.answerable || (event.provider == Provider::Traecli && entry.in_dialog) {
                    entry.clear_wait();
                }
                let index = id
                    .as_ref()
                    .and_then(|id| entry.tools.iter().rposition(|t| &t.id == id))
                    .or_else(|| {
                        entry.tools.iter().position(|t| {
                            t.finished.is_none()
                                && t.name == name
                                && (input_key.is_none() || t.input_key == input_key)
                        })
                    })
                    .or_else(|| {
                        entry
                            .tools
                            .iter()
                            .position(|t| t.finished.is_none() && t.name == name)
                    });
                match index {
                    Some(i) => {
                        let tool = &mut entry.tools[i];
                        tool.finished = Some(date.max(tool.started));
                        tool.failed = failed;
                        // Aider never says a command failed: how it went is unknown.
                        let failed = (event.provider != Provider::Aider).then_some(failed);
                        entry.handoff.finished(&entry.tools[i].id, failed, None);
                    }
                    None => {
                        // Cursor tells of a tool only once it ran.
                        let mut tool = ToolUse::new(
                            &id.unwrap_or_else(|| format!("{:x}", rand_id())),
                            if name.is_empty() { "Tool" } else { &name },
                            None,
                            started.unwrap_or(date),
                        );
                        tool.finished = Some(date);
                        tool.failed = failed;
                        tool.input_key = input_key;
                        entry.tools.push(tool);
                        entry.trim_tools();
                    }
                }
            }
            Kind::Permission(_)
                if (entry.provider == Provider::Hermes
                    || (entry.provider == Provider::Droid && entry.asking))
                    && entry.next_ask.is_none()
                    && matches!(&event.kind, Kind::Permission(p) if p.tool.is_empty()) =>
            {
                // Hermes asks a question the island can't answer with a key: in Hermes.
                // So does Droid one it couldn't read, which made the session wait already.
                entry.open_turn(date);
                entry.asking = true;
            }
            Kind::Permission(mut permission) => {
                entry.open_turn(date);
                // Grok's and Copilot's prompts name no tool: the one their last PreToolUse named waits.
                if permission.tool.is_empty() {
                    let mut asked = entry.next_ask.clone().unwrap_or_else(|| {
                        let mut asked = Permission::new(
                            &permission.request_id,
                            "Tool",
                            permission.summary.as_deref(),
                            false,
                            permission.since,
                        );
                        // A prompt's own message (Copilot's) is only a summary
                        // of it: Deny answers it, never Allow (#417).
                        if !permission.detail.is_empty() {
                            asked.set_content(&permission.detail, false, None);
                        }
                        asked
                    });
                    asked.request_id = permission.request_id.clone();
                    asked.since = permission.since;
                    // What the prompt itself says it offers (Copilot's second choice, #417).
                    asked.offers_always |= permission.offers_always;
                    permission = asked;
                }
                // TRAE CLI asks its questions and plans in its own terminal (#317).
                entry.in_dialog =
                    event.provider == Provider::Traecli && super::trae::asked_in_cli(&permission);
                entry.permission = Some(permission);
                // Codex through hooks only hears of a request: Codex asks in its terminal (#236).
                entry.answerable = event.provider.answers_permissions()
                    && via_of(event.provider, &event.session_id).is_none();
                entry.asking = false;
            }
            Kind::HeldPermission(permission) => {
                entry.open_turn(date);
                entry.permission = Some(permission);
                entry.in_dialog = false;
                entry.answerable = true;
                entry.asking = false;
            }
            Kind::PermissionSettled(request) => {
                if request.is_none()
                    || entry.permission.as_ref().map(|p| &p.request_id) == request.as_ref()
                {
                    entry.clear_wait();
                }
            }
            // The notice that follows Grok's question names the one its card shows.
            Kind::Question
                if event.provider == Provider::Grok
                    && entry
                        .permission
                        .as_ref()
                        .is_some_and(Permission::asks_questions) => {}
            Kind::Question => {
                entry.open_turn(date);
                entry.asking = true;
            }
            Kind::Reply(text) => {
                entry.last_text = Some(text.clone());
                entry.append(ChatRole::Assistant, text, date, &mut message_id);
            }
            Kind::Stopped { last_text, failed } => {
                if entry.turn_open || entry.permission.is_some() || entry.asking {
                    entry.turn_open = false;
                    entry.next_ask = None;
                    entry.turn_ended = Some(date);
                    entry.completed = !failed;
                    entry.clear_wait();
                    for tool in &mut entry.tools {
                        if tool.finished.is_none() {
                            tool.finished = Some(date.max(tool.started));
                            // Stopped with the turn: an edit it made is not counted.
                            entry.handoff.stopped(&tool.id);
                        }
                    }
                    entry.handoff.end();
                    if let Some(text) = last_text {
                        entry.last_text = Some(text.clone());
                        let repeated = entry
                            .chat
                            .last()
                            .is_some_and(|m| m.role == ChatRole::Assistant && m.text == text);
                        if !repeated {
                            entry.append(ChatRole::Assistant, text, date, &mut message_id);
                        }
                    }
                    if let Some(last) = entry
                        .chat
                        .last_mut()
                        .filter(|m| m.role == ChatRole::Assistant)
                    {
                        last.ends_turn = true;
                    }
                }
            }
            Kind::Failed { rate_limited } => {
                if !entry.turn_open {
                    entry.failed_at = Some(date);
                    entry.rate_limited = rate_limited;
                }
            }
            Kind::Model(model) => entry.model = Some(model),
            Kind::MayAsk(permission) => entry.next_ask = Some(permission),
            Kind::Title(title) => entry.title = Some(title),
            Kind::Usage { key, tokens, cost } => {
                entry.usage.insert(key, (tokens, cost));
            }
            Kind::Client(name) => entry.client = Some(name),
            Kind::NoAsk(no_ask) => entry.no_ask = no_ask,
            Kind::Effort(effort) => entry.effort = Some(effort),
            Kind::Tasks(tasks) => entry.tasks = (tasks.total > 0).then_some(tasks),
        }
        self.message_id = message_id;
    }

    /// The person answered the request here; the agent tells when it moves on.
    /// The agent shows its own dialog for the request now: the island
    /// answers it there, with keys (Qwen Code, #239).
    pub fn move_to_dialog(&mut self, id: &str, request: &str) {
        if let Some(entry) = self.entries.get_mut(id)
            && entry
                .permission
                .as_ref()
                .is_some_and(|p| p.request_id == request)
        {
            entry.in_dialog = true;
        }
    }

    /// The agent's release is too old for the island to answer its dialog,
    /// or the island can't tell: the request is answered in the agent (#417).
    pub fn keep_in_agent(&mut self, id: &str, request: &str) {
        if let Some(entry) = self.entries.get_mut(id)
            && entry
                .permission
                .as_ref()
                .is_some_and(|p| p.request_id == request)
        {
            entry.answerable = false;
        }
    }

    /// The agent's dialog turned out to offer Always, as its log told a
    /// moment after it asked (Copilot CLI, #417).
    pub fn offer_always(&mut self, id: &str, request: &str) {
        if let Some(permission) = self
            .entries
            .get_mut(id)
            .and_then(|entry| entry.permission.as_mut())
            .filter(|p| p.request_id == request)
        {
            permission.offers_always = true;
        }
    }

    /// Whether a Grok session's turn just ended on a rate limit not known yet
    /// to be its plan's.
    pub fn awaits_grok_limit(&self, now: Time) -> bool {
        self.entries.values().any(|e| e.awaits_grok_limit(now))
    }

    /// Grok's plan, from the limits reading: when it was read and, when it is
    /// spent, its reset, which a turn its rate limit ended waits for; None
    /// while there is no reading. Grok says `rate_limit` for a busy server
    /// too, so with room left in the plan the turn only failed (#602).
    pub fn grok_plan_read(&mut self, plan: Option<(Time, Option<Time>)>, now: Time) {
        for entry in self.entries.values_mut() {
            if !entry.awaits_grok_limit(now) {
                continue;
            }
            let Some(at) = entry.failed_at else { continue };
            match plan {
                Some((_, Some(resets_at))) if at < resets_at => {
                    entry.limit = Some(LimitStop {
                        at,
                        resets_at: Some(resets_at),
                        kind: None,
                    });
                }
                Some((read, _)) => entry.plan_has_room |= read > at,
                None => entry.plan_has_room = true,
            }
        }
    }

    pub fn resolve(&mut self, id: &str, request: &str) {
        if let Some(entry) = self.entries.get_mut(id)
            && entry
                .permission
                .as_ref()
                .is_some_and(|p| p.request_id == request)
        {
            entry.clear_wait();
        }
    }

    pub fn acknowledge(&mut self, id: &str, now: Time) {
        if let Some(entry) = self.entries.get_mut(id) {
            entry.acknowledged = Some(now);
        }
    }

    pub fn purge_content(&mut self) {
        for entry in self.entries.values_mut() {
            entry.title = None;
            entry.last_text = None;
            entry.chat.clear();
            for tool in &mut entry.tools {
                tool.summary = None;
            }
            if let Some(tasks) = &mut entry.tasks {
                tasks.current = None;
                tasks.items.clear();
            }
            entry.handoff.purge();
        }
    }

    /// Drops sessions whose process is gone, and Cursor and Antigravity
    /// conversations long quiet.
    pub fn prune(&mut self, now: Time, alive: impl Fn(i32) -> bool) {
        let gone: Vec<String> = self
            .entries
            .iter()
            .filter(|(_, e)| {
                (e.pid > 0 && !alive(e.pid))
                    // A Hermes session whose client wasn't found lives in its
                    // gateway: it goes when its client closes, or once long quiet.
                    // So does a session Kimi Code's server or VS Code holds: those outlive it.
                    || ((matches!(e.provider, Provider::Cursor | Provider::Antigravity)
                        || (e.provider == Provider::Hermes && e.pid <= 0)
                        || (e.provider == Provider::Kimi
                            && matches!(
                                e.client.as_deref(),
                                Some(super::kimi::KAP_CLIENT | super::kimi::VSCODE_CLIENT)
                            ))
                        // So does the Qoder IDE's language server (#318).
                        || (e.provider == Provider::Qoder
                            && e.client.as_deref() == Some(super::qoder::IDE_CLIENT))
                        // So does the engine Kilo Code's VS Code and JetBrains extensions run (#315),
                        // and Kilo Desktop's (#640).
                        || (e.provider == Provider::Kilo && super::kilo::outlived(e.client.as_deref()))
                        // So does the TRAE IDE's helper process, which runs every task's hooks (#317).
                        || e.provider == Provider::Trae
                        // So does the CodeBuddy IDE's process (#319).
                        || (e.provider == Provider::Codebuddy
                            && e.client
                                .as_deref()
                                .is_some_and(|c| c != super::codebuddy::CLI_CLIENT))
                        // So does OpenCode 2's background server, which runs every session (#424).
                        || in_opencode_server(e))
                        && !e.turn_open
                        && e.permission.is_none()
                        && now - e.heard > QUIET_FOR)
            })
            .map(|(id, _)| id.clone())
            .collect();
        for id in gone {
            self.entries.remove(&id);
            self.phases.remove(&id);
        }
    }

    pub fn clear(&mut self) {
        self.entries.clear();
        self.phases.clear();
    }

    pub fn phase(entry: &Entry, now: Time) -> SessionPhase {
        if entry.permission.is_some() {
            return SessionPhase::WaitingPermission;
        }
        if entry.asking {
            return SessionPhase::WaitingInput;
        }
        if entry.turn_open || entry.settles(now) {
            return if entry.open_tool().is_some() {
                SessionPhase::RunningTool
            } else {
                SessionPhase::Generating
            };
        }
        if let Some(ended) = entry.turn_ended
            && entry.completed
            && now - ended < FINISHED_FOR
            && entry.acknowledged.unwrap_or(f64::MIN) < ended
        {
            return SessionPhase::Finished;
        }
        if entry.limit.is_some_and(|limit| limit.holds(now)) {
            return SessionPhase::Limited;
        }
        SessionPhase::Idle
    }

    /// The sessions as the island shows them, with the changes worth a notice.
    pub fn snapshot(
        &mut self,
        now: Time,
        policy: ContentPolicy,
        place: impl Fn(&Entry) -> Place,
        branch: impl Fn(&str) -> Option<String>,
    ) -> (Vec<Session>, Vec<SessionEvent>) {
        let mut sessions = Vec::new();
        let mut events = Vec::new();
        let mut ids: Vec<&String> = self.entries.keys().collect();
        ids.sort();
        for id in ids {
            let entry = &self.entries[id];
            let phase = Self::phase(entry, now);
            let previous = self.phases.get(id).copied();
            let since = match previous {
                Some((p, since)) if p == phase => since,
                _ => now,
            };
            if let Some((previous, _)) = previous
                && previous != phase
            {
                match phase {
                    SessionPhase::WaitingPermission => events.push(SessionEvent::NeedsPermission {
                        id: id.clone(),
                        tool: entry
                            .permission
                            .as_ref()
                            .map(|p| p.tool.clone())
                            .unwrap_or_default(),
                    }),
                    SessionPhase::WaitingInput => {
                        events.push(SessionEvent::NeedsInput { id: id.clone() })
                    }
                    SessionPhase::Finished if previous.is_active() || previous.is_waiting() => {
                        events.push(SessionEvent::Finished {
                            id: id.clone(),
                            duration: entry.turn_started.zip(entry.turn_ended).map(|(s, e)| e - s),
                        })
                    }
                    _ => {}
                }
            }
            let mut shown = session(
                id,
                entry,
                phase,
                since,
                policy,
                place(entry),
                branch(&entry.cwd),
            );
            if entry.settles(now) {
                shown.failed_at = None;
                shown.turn_ended_at = None;
            }
            sessions.push(shown);
        }
        for session in &sessions {
            self.phases
                .insert(session.id.clone(), (session.phase, session.phase_since));
        }
        (sessions, events)
    }
}

fn session(
    id: &str,
    entry: &Entry,
    phase: SessionPhase,
    since: Time,
    policy: ContentPolicy,
    place: Place,
    branch: Option<String>,
) -> Session {
    let previews = policy.previews;
    let mut timeline = entry.tools.clone();
    if !previews {
        for tool in &mut timeline {
            tool.summary = None;
        }
    }
    let project = match entry.provider {
        Provider::Zcode => zcode_project(&entry.cwd),
        Provider::Kilo => super::kilo::project(&entry.cwd),
        _ => project_name(&entry.cwd),
    };
    let mut tokens = Tokens::default();
    let mut cost = 0.0;
    for (part, part_cost) in entry.usage.values() {
        tokens += *part;
        cost += part_cost;
    }
    // A request only the agent can answer is shown as waiting there.
    // Grok's is answered with keys, where its terminal takes them. Hermes's
    // with keys in its classic terminal UI, through its gateway anywhere else.
    // Qwen Code's question or plan with keys, in its own dialog; its tools'
    // through the hook the island holds (#239).
    // Gemini CLI's and Copilot CLI's dialogs take keys too (#417).
    let keyed = entry.provider == Provider::Grok
        || entry.provider == Provider::Droid
        || entry.provider == Provider::Gemini
        || entry.provider == Provider::Copilot
        || (entry.provider == Provider::Qwen
            && (entry.in_dialog
                || entry
                    .permission
                    .as_ref()
                    .is_some_and(super::qwen::answered_by_keys)));
    // CodeBuddy Code's tools through the hook the island holds; its
    // questions, plans and tools once let go by keys in its dialog. Its agent
    // in an editor (the CodeBuddy IDE, its VS Code and JetBrains plugins)
    // asks in the editor's own window (#319).
    let codebuddy_ide = entry.provider == Provider::Codebuddy
        && entry
            .client
            .as_deref()
            .is_some_and(|c| c != super::codebuddy::CLI_CLIENT);
    // The Qoder IDE's agent asks in its own window, whatever its hook answers (#318).
    let qoder_ide = entry.provider == Provider::Qoder
        && entry.client.as_deref() == Some(super::qoder::IDE_CLIENT);
    // The TRAE IDE asks in its own window; TRAE CLI's questions and plans,
    // and a tool's request once let go, in its terminal (#317).
    let trae_ide = entry.provider == Provider::Trae;
    let traecli_dialog = entry.provider == Provider::Traecli && entry.in_dialog;
    let keyed = keyed
        || (entry.provider == Provider::Codebuddy
            && (entry.in_dialog
                || entry
                    .permission
                    .as_ref()
                    .is_some_and(super::codebuddy::answered_by_keys)));
    // MiniMax's tools through the hook the island holds for a few seconds;
    // its questions, plans and tools once let go by keys in its dialog (#320).
    let keyed = keyed
        || (entry.provider == Provider::Minimax
            && (entry.in_dialog
                || entry
                    .permission
                    .as_ref()
                    .is_some_and(super::minimax::answered_by_keys)));
    // Cline's CLI takes keys where its terminal does, and an approval
    // through Cline's hub anywhere; its extension asks in its own panel (#241).
    let client = entry.client.as_deref();
    let cline_answers = entry.provider == Provider::Cline
        && client != Some(super::cline::EXTENSION_CLIENT)
        && (place.takes_keys
            || (client == Some(super::cline::HUB_CLIENT)
                && entry
                    .permission
                    .as_ref()
                    .is_some_and(|p| !p.asks_questions())));
    // Kimi Code's terminal UI takes keys where its terminal does; its server
    // answers for `kimi web` and its app; its VS Code extension asks in its
    // own panel (#240).
    let kimi_served = entry.provider == Provider::Kimi && client == Some(super::kimi::KAP_CLIENT);
    let kimi_answers = entry.provider == Provider::Kimi
        && client != Some(super::kimi::VSCODE_CLIENT)
        && (kimi_served || place.takes_keys);
    // Goose's CLI takes keys where its terminal does; its app and editors
    // ask in their own windows (#313).
    let goose_answers = entry.provider == Provider::Goose
        && client == Some(super::goose::CLI_CLIENT)
        && place.takes_keys;
    // Aider's questions take keys where the island reads its terminal's screen (#314).
    let aider_answers = entry.provider == Provider::Aider
        && client == Some(super::aider::SCREEN_CLIENT)
        && place.takes_keys;
    let in_agent = entry.permission.is_some()
        && (!entry.answerable
            || (keyed && !place.takes_keys)
            || (entry.provider == Provider::Goose && !goose_answers)
            || (entry.provider == Provider::Cline && !cline_answers)
            || (entry.provider == Provider::Kimi && !kimi_answers)
            || (entry.provider == Provider::Aider && !aider_answers)
            // Command Code's through the mod that holds them; once let go, in its own dialog (#324).
            || (entry.provider == Provider::Commandcode && entry.in_dialog)
            || codebuddy_ide
            || qoder_ide
            || trae_ide
            || traecli_dialog);
    let editor = ((entry.provider == Provider::Cline
        && client == Some(super::cline::EXTENSION_CLIENT))
        || (entry.provider == Provider::Kimi && client == Some(super::kimi::VSCODE_CLIENT))
        || (entry.provider == Provider::Goose && client == Some(super::goose::EDITOR_CLIENT)))
    .then(|| super::cline::editor_name(place.host_name.as_deref()))
    .or_else(|| codebuddy_ide.then(|| super::codebuddy::editor_name(place.host_name.as_deref())))
    .or_else(|| qoder_ide.then(|| super::qoder::editor_name(place.host_name.as_deref())))
    .or_else(|| {
        (entry.provider == Provider::Kilo)
            .then(|| super::kilo::shown_in(client, place.host_name.as_deref()))
            .flatten()
    })
    .or_else(|| trae_ide.then(|| super::trae::editor_name(place.host_name.as_deref())));
    let (handoff, session_handoff) = entry.handoff.handoffs(
        !entry.turn_open && entry.turn_ended.is_some(),
        None,
        entry.last_text.as_deref(),
        &entry.cwd,
        previews,
    );
    Session {
        id: id.to_owned(),
        provider: entry.provider,
        pid: entry.pid,
        cwd: entry.cwd.clone(),
        project: project.clone(),
        name: project,
        name_source: None,
        branch,
        model: entry.model.clone(),
        model_name: entry.model.clone(),
        effort: entry.effort.clone(),
        edits: None,
        handoff,
        session_handoff,
        failed_at: entry.failed_at,
        started_at: None,
        turn_ended_at: entry.turn_ended,
        turn_completed: phase == SessionPhase::Finished,
        host: place.host,
        accepts_replies: place.accepts_replies,
        host_name: place.host_name,
        remote: None,
        windows_folder: None,
        phase,
        phase_since: since,
        wait_seen: None,
        turn_started: entry.turn_started,
        last_active: Some(entry.turn_ended.map_or(entry.heard, |t| t.max(entry.heard))),
        looked_at: entry.acknowledged,
        waiting_for: (in_agent || entry.asking).then(|| ANSWER_IN_TERMINAL.to_owned()),
        current_tool: matches!(
            phase,
            SessionPhase::RunningTool | SessionPhase::WaitingPermission
        )
        .then(|| entry.open_tool().cloned())
        .flatten(),
        permission: if in_agent {
            None
        } else {
            entry.permission.clone()
        },
        waiting_diffs: if in_agent {
            entry
                .permission
                .as_ref()
                .map(|p| p.diffs.clone())
                .unwrap_or_default()
        } else {
            Vec::new()
        },
        timeline,
        subagents: Vec::new(),
        tasks: entry.tasks.clone().map(|mut tasks| {
            if !previews {
                tasks.current = None;
                tasks.items.clear();
            }
            tasks
        }),
        tokens,
        cost,
        context: None,
        can_stop: false,
        can_compact: false,
        stopped_at: None,
        auto_continue: None,
        title: entry.title.clone().filter(|_| previews),
        last_text: entry.last_text.clone().filter(|_| previews),
        last_text_at: None,
        sentence: None,
        asks: false,
        needs_answer: false,
        recap: None,
        turn_done: entry.completed,
        hooked: true,
        chat: if previews {
            entry.chat.clone()
        } else {
            Vec::new()
        },
        background_label: None,
        services: 0,
        running: Vec::new(),
        ended: None,
        background: None,
        limit_stop: entry.limit.filter(|_| phase == SessionPhase::Limited),
        account: None,
        account_label: None,
        account_id: None,
        auto_mode: entry.no_ask,
        let_through: Vec::new(),
        phone_answers: Vec::new(),
        later_asks: Vec::new(),
        via: via_of(entry.provider, &entry.session_id).map(str::to_owned),
        origin: None,
        editor,
        served: kimi_served,
        page: (entry.provider == Provider::Deepseek)
            .then(|| super::deepseek::page(entry.client.as_deref()))
            .flatten(),
        quiet: None,
    }
}

/// Whether a Hermes session's approvals take the island's keys: its classic
/// terminal UI's do; its Ink UI's and its app's go through its gateway.
pub fn hermes_takes_keys(client: Option<&str>) -> bool {
    client.is_none_or(|c| c == "cli")
}

/// The agent process a hook came from: above the hook's own process (this
/// app run with `--hook`) and the shells the agent started it in, the first
/// process that is none of these.
pub fn agent_process(chain: &[(u32, String)], hint: i32) -> i32 {
    // TRAE's sandbox runs the IDE's hooks for the moment they take: its
    // helper process above it is the agent's (#317). On Linux the sandbox
    // ships bubblewrap beside it, which may sit between them.
    const SHELLS: [&str; 15] = [
        "openbar.exe",
        "powershell.exe",
        "pwsh.exe",
        "cmd.exe",
        "bash.exe",
        "sh.exe",
        "conhost.exe",
        "nc",
        "sh",
        "bash",
        "zsh",
        "dash",
        "trae-sandbox",
        "trae-sandbox.exe",
        "bwrap",
    ];
    let own = std::env::current_exe()
        .ok()
        .and_then(|p| p.file_name().map(|n| n.to_string_lossy().to_lowercase()));
    chain
        .iter()
        .find(|(_, name)| {
            let name = name.to_lowercase();
            !SHELLS.contains(&name.as_str()) && Some(&name) != own.as_ref()
        })
        .map(|(pid, _)| *pid as i32)
        .unwrap_or(hint)
}

/// The command New session starts for an agent, in a console of its own.
pub fn command_name(provider: Provider) -> Option<&'static str> {
    match provider {
        Provider::Gemini => Some("gemini"),
        Provider::Copilot => Some("copilot"),
        Provider::Opencode => Some("opencode"),
        Provider::Cursor => Some("cursor-agent"),
        Provider::Pi => Some("pi"),
        Provider::Vibe => Some("vibe"),
        Provider::Devin => Some("devin"),
        Provider::Antigravity => Some("agy"),
        Provider::Grok => Some("grok"),
        Provider::Zcode => Some("zcode"),
        Provider::Hermes => Some("hermes"),
        Provider::Qwen => Some("qwen"),
        Provider::Droid => Some("droid"),
        Provider::Cline => Some("cline"),
        Provider::Kimi => Some("kimi"),
        Provider::Kiro => Some("kiro-cli"),
        Provider::Openclaw => Some("openclaw"),
        Provider::Goose => Some("goose"),
        Provider::Aider => Some("aider"),
        Provider::Amp => Some("amp"),
        Provider::Deepseek => Some("dsh"),
        Provider::Codebuddy => Some("codebuddy"),
        // `commandcode`, never `cmd`: Windows has a `cmd` of its own (#324).
        Provider::Commandcode => Some("commandcode"),
        Provider::Minimax => Some("mcode"),
        Provider::Mimo => Some("mimo"),
        Provider::Ohmypi => Some("omp"),
        Provider::Qoder => Some("qodercli"),
        Provider::Kilo => Some("kilo"),
        // TRAE CLI 2.0's installer names it `traecli` (#317). The TRAE IDE has
        // no command of its own: its sessions start in its window.
        Provider::Traecli => Some("traecli"),
        Provider::Claude | Provider::Codex | Provider::Trae | Provider::Custom => None,
    }
}

/// Whether a reply typed into the agent's terminal takes one Return only.
/// The others get a second one a moment later, for the agents whose prompt
/// takes a quick Return as part of the paste (Gemini CLI). ZCode's sends
/// on the first, and a second would land on the permission prompt the
/// reply may open at once, where Return picks Deny (#245). Hermes's sends on
/// the first too, and there a second would pick Allow once (#244). Qwen
/// Code's sends on the first in a Unix terminal, where two at its empty
/// prompt would send the reply it suggests; in a Windows console it takes
/// a quick one as part of the paste, like Gemini CLI (#239).
pub fn takes_one_return(provider: Provider) -> bool {
    if provider == Provider::Qwen {
        return !cfg!(windows);
    }
    // Cline sends on the first return; a second would approve the tool it
    // may ask about next (#241). So does Kimi Code, where a second picks
    // "Approve once" in the dialog its reply may open at once (#240), and
    // Kiro CLI, whose "Allow once" a second would take (#238), Goose, whose
    // dialog takes Return for Allow (#313), and Aider, whose next question
    // takes its Yes on a Return (#314). CodeBuddy Code sends on the first
    // too, and a second at its empty prompt would send the reply it suggests
    // next (#319). So does MiniMax Code CLI (#320).
    matches!(
        provider,
        Provider::Codebuddy
            | Provider::Minimax
            | Provider::Zcode
            | Provider::Hermes
            | Provider::Cline
            | Provider::Kimi
            | Provider::Kiro
            | Provider::Goose
            | Provider::Aider
    )
}

/// Whether New session can start the agent with its first prompt. ZCode's
/// terminal UI takes none (`--prompt` runs headless, without asking
/// anything), so it is found and connected but not offered there.
/// Kimi Code's takes none either (`--prompt` runs headless too), nor
/// Aider's (`--message` sends it and quits), nor Amp's (`-x` runs headless;
/// a prompt on its input leaves no terminal).
pub fn starts_with_prompt(provider: Provider) -> bool {
    !matches!(
        provider,
        Provider::Zcode | Provider::Kimi | Provider::Aider | Provider::Amp | Provider::Deepseek
    )
}

/// Grok CLI's: its model and effort for this session alone, and the commands
/// it may run without asking, before the prompt (#602). Grok reads its allow
/// rules as Claude Code does, a chained command by its every part.
pub fn grok_start_arguments(
    prompt: &str,
    model: Option<&str>,
    effort: Option<&str>,
    allowed: &[String],
) -> Vec<String> {
    let mut arguments = Vec::new();
    // As one word each, so no value reads as another option.
    if let Some(model) = model.filter(|m| !m.is_empty()) {
        arguments.push(format!("--model={model}"));
    }
    if let Some(effort) = effort.filter(|e| super::background::is_effort(e)) {
        arguments.push(format!("--reasoning-effort={effort}"));
    }
    arguments.extend(allowed.iter().map(|rule| format!("--allow={rule}")));
    arguments.extend(start_arguments(Provider::Grok, prompt));
    arguments
}

/// The arguments that open the agent's terminal UI with a first prompt
/// already sent: `gemini -i`, `copilot -i`, `agy -i`, `qwen -i`, `opencode --prompt`, `mimo --prompt`, `kilo --prompt`, `devin --`, `grok --`, `qodercli --`, `traecli --`,
/// `openclaw tui --message`, and `cursor-agent`, `pi` and `vibe` take it as it is (AgentCLI in
/// ClaudeBackgroundSessions.swift). OpenClaw's terminal UI is `openclaw tui` even without one.
pub fn start_arguments(provider: Provider, prompt: &str) -> Vec<String> {
    let prompt = prompt.trim();
    if prompt.is_empty() {
        return match provider {
            Provider::Openclaw => vec!["tui".into()],
            Provider::Goose => vec!["session".into()],
            _ => Vec::new(),
        };
    }
    match provider {
        Provider::Gemini | Provider::Copilot | Provider::Antigravity | Provider::Qwen => {
            vec!["-i".into(), prompt.into()]
        }
        Provider::Opencode | Provider::Mimo | Provider::Kilo => {
            vec!["--prompt".into(), prompt.into()]
        }
        Provider::Cursor | Provider::Pi | Provider::Vibe => vec![prompt.into()],
        // After `--` a prompt that starts like one of Droid's commands is still a prompt.
        // Qoder CLI keeps its terminal UI with a prompt given after `--` (#318).
        // So does TRAE CLI's (#317).
        Provider::Devin
        | Provider::Grok
        | Provider::Droid
        | Provider::Codebuddy
        | Provider::Minimax
        | Provider::Qoder
        | Provider::Traecli => {
            vec!["--".into(), prompt.into()]
        }
        // On a terminal, `hermes chat -q` opens the session with it as the first turn.
        Provider::Hermes => vec!["chat".into(), "-q".into(), prompt.into()],
        // `kiro-cli chat <question>` opens its terminal UI with the question as the first turn.
        Provider::Kiro => vec!["chat".into(), prompt.into()],
        Provider::Openclaw => vec!["tui".into(), "--message".into(), prompt.into()],
        // A prompt alone runs Cline headless; `--tui` keeps its terminal UI with it as the first turn.
        Provider::Cline => vec!["--tui".into(), prompt.into()],
        // `goose run -s` stays in its terminal UI once the first turn is done.
        Provider::Goose => vec!["run".into(), "-s".into(), "-t".into(), prompt.into()],
        // Command Code reads a first word that names one of its commands as
        // that command, `--` or not; with a space around it, it is a prompt,
        // which Command Code trims, and one starting with `-` isn't an option (#324).
        Provider::Commandcode => vec![format!(" {prompt} ")],
        // `omp launch --` takes a prompt that names one of its commands, or starts with
        // `-` or `@`, as a prompt (#323).
        Provider::Ohmypi => vec!["launch".into(), "--".into(), prompt.into()],
        Provider::Zcode
        | Provider::Kimi
        | Provider::Aider
        | Provider::Amp
        | Provider::Deepseek
        | Provider::Trae
        | Provider::Claude
        | Provider::Codex
        | Provider::Custom => Vec::new(),
    }
}

/// What a folder's checkout is on, read from its repository's HEAD (#233).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Head {
    Branch(String),
    /// HEAD names a commit, not a branch.
    Detached,
    /// No repository found, or its HEAD couldn't be read.
    Unknown,
}

/// The HEAD of the repository a folder is in, a linked worktree's own one
/// included.
pub fn read_head(folder: &str) -> Head {
    if folder.is_empty() {
        return Head::Unknown;
    }
    let mut path = PathBuf::from(folder);
    for _ in 0..32 {
        let git = path.join(".git");
        if git.exists() {
            let head = if git.is_dir() {
                git.join("HEAD")
            } else {
                // A worktree's .git file names its own folder.
                let Some(line) = std::fs::read_to_string(&git).ok().and_then(|text| {
                    Some(
                        text.lines()
                            .next()?
                            .strip_prefix("gitdir:")?
                            .trim()
                            .to_owned(),
                    )
                }) else {
                    return Head::Unknown;
                };
                let dir = PathBuf::from(&line);
                if dir.is_absolute() {
                    dir
                } else {
                    path.join(dir)
                }
                .join("HEAD")
            };
            let Ok(text) = std::fs::read_to_string(head) else {
                return Head::Unknown;
            };
            let text = text.trim();
            return match text.strip_prefix("ref: refs/heads/") {
                Some(branch) if !branch.is_empty() => Head::Branch(branch.to_owned()),
                // An unborn or odd ref still isn't a commit: say nothing new.
                _ if text.starts_with("ref:") => Head::Unknown,
                _ => Head::Detached,
            };
        }
        if !path.pop() {
            return Head::Unknown;
        }
    }
    Head::Unknown
}

/// The branch a folder's repository is on, read from its HEAD.
pub fn read_branch(folder: &str) -> Option<String> {
    match read_head(folder) {
        Head::Branch(branch) => Some(branch),
        Head::Detached | Head::Unknown => None,
    }
}

/// A session's branch as its checkout has it now: a checkout inside the
/// session shows at once, a detached HEAD shows none, and a folder this
/// machine can't read keeps what the agent said.
pub fn live_branch(reported: Option<String>, head: &Head) -> Option<String> {
    match head {
        Head::Branch(branch) => Some(branch.clone()),
        Head::Detached => None,
        Head::Unknown => reported,
    }
}

// MARK: Installing

pub mod installer {
    //! Puts the island's hooks into Gemini CLI, Copilot CLI, Cursor, Mistral
    //! Vibe, Devin CLI and Google Antigravity, and its plugin into OpenCode
    //! and Pi, only when the person presses Install. A file of the agent's
    //! keeps the island's entries beside the person's own, copied aside
    //! first; Copilot, OpenCode and Pi read a folder, where the island writes
    //! a file of its own.

    use super::*;
    use crate::hooks::installer as claude;

    pub const EVENT_TIMEOUT: u64 = 5;
    pub const GEMINI_EVENTS: [&str; 7] = [
        "SessionStart",
        "SessionEnd",
        "BeforeAgent",
        "AfterAgent",
        "BeforeTool",
        "AfterTool",
        "Notification",
    ];
    pub const COPILOT_EVENTS: [&str; 9] = [
        "sessionStart",
        "sessionEnd",
        "userPromptSubmitted",
        "preToolUse",
        "postToolUse",
        "postToolUseFailure",
        "agentStop",
        "errorOccurred",
        "notification",
    ];
    /// Cursor blocks an action when a hook that may allow or deny it answers
    /// with nothing, so only hooks that only tell are installed.
    pub const CURSOR_EVENTS: [&str; 8] = [
        "sessionStart",
        "sessionEnd",
        "beforeSubmitPrompt",
        "afterAgentThought",
        "afterAgentResponse",
        "postToolUse",
        "postToolUseFailure",
        "stop",
    ];
    pub const CURSOR_CONTINUES: [&str; 1] = ["beforeSubmitPrompt"];
    /// Mistral Vibe's hook types. `post_agent` runs after subagents' turns
    /// too, so the end of the person's turn is heard from `notification`.
    pub const VIBE_EVENTS: [&str; 6] = [
        "session_start",
        "session_end",
        "pre_agent",
        "pre_tool",
        "post_tool",
        "notification",
    ];
    /// Devin CLI's events, in Claude Code's format. `PermissionRequest` is
    /// only heard: the hook answers nothing, so Devin asks in its terminal.
    pub const DEVIN_EVENTS: [&str; 7] = [
        "SessionStart",
        "SessionEnd",
        "UserPromptSubmit",
        "PreToolUse",
        "PostToolUse",
        "PermissionRequest",
        "Stop",
    ];

    /// Grok CLI's events (xAI's Grok Build, user guide "Hooks"), in a file of
    /// the island's own in its `hooks` folder, without a matcher, which Grok
    /// refuses on events that aren't a tool's. Each only tells: Grok goes on
    /// whatever the hook answers, and asks in its terminal.
    pub const GROK_EVENTS: [&str; 11] = [
        "SessionStart",
        "SessionEnd",
        "UserPromptSubmit",
        "PreToolUse",
        "PostToolUse",
        "PostToolUseFailure",
        "PermissionDenied",
        "Notification",
        "Stop",
        "StopFailure",
        "StopCancelled",
    ];

    /// Kiro CLI's triggers (kiro.dev/docs/hooks/types), named as Claude Code's
    /// are. Only `PermissionRequest` waits for the island's answer.
    pub const KIRO_EVENTS: [&str; 7] = super::super::kiro::EVENTS;

    /// ZCode's events (its hooks guide, zcode.z.ai/en/docs/hooks), every one
    /// it has: its config refuses any other name. They sit under
    /// `hooks.events` in its CLI config, which also says `hooks.enabled`.
    pub const ZCODE_EVENTS: [&str; 7] = [
        "SessionStart",
        "UserPromptSubmit",
        "PreToolUse",
        "PermissionRequest",
        "PostToolUse",
        "PostToolUseFailure",
        "Stop",
    ];

    /// Google Antigravity's lifecycle hooks (its hooks.json guide). It has no
    /// session or prompt hooks: a turn is heard from the model's invocations.
    pub const ANTIGRAVITY_EVENTS: [&str; 5] = [
        "PreInvocation",
        "PreToolUse",
        "PostToolUse",
        "PostInvocation",
        "Stop",
    ];
    /// Antigravity's tool hooks sit in groups with a matcher; the rest are flat.
    pub const ANTIGRAVITY_TOOL_EVENTS: [&str; 2] = ["PreToolUse", "PostToolUse"];
    /// Codex's hooks (codex-rs/hooks), in Claude Code's format, written into
    /// a Codex home other than the one the island hears through Codex's
    /// app-server (#236). A permission is only heard: Codex asks in its terminal.
    pub const CODEX_EVENTS: [&str; 7] = [
        "SessionStart",
        "SessionEnd",
        "UserPromptSubmit",
        "PreToolUse",
        "PostToolUse",
        "PermissionRequest",
        "Stop",
    ];
    /// Events Codex and Claude Code match against a tool name.
    pub const CLAUDE_TOOL_EVENTS: [&str; 4] = [
        "PreToolUse",
        "PostToolUse",
        "PostToolUseFailure",
        "PermissionRequest",
    ];
    /// What a tool with Claude Code style hooks gets (#236): Claude Code's
    /// events, each only heard.
    pub const CUSTOM_EVENTS: [&str; 9] = [
        "SessionStart",
        "SessionEnd",
        "UserPromptSubmit",
        "PreToolUse",
        "PostToolUse",
        "PostToolUseFailure",
        "PermissionRequest",
        "Notification",
        "Stop",
    ];
    /// The agents whose config folder can be named by hand, beside the one
    /// their home variable or default names (#236).
    pub const FOLDERS_BY_HAND: [Provider; 15] = [
        Provider::Codex,
        Provider::Gemini,
        Provider::Copilot,
        Provider::Pi,
        Provider::Vibe,
        Provider::Grok,
        Provider::Qwen,
        Provider::Droid,
        Provider::Kimi,
        Provider::Codebuddy,
        Provider::Minimax,
        Provider::Qoder,
        Provider::Kilo,
        Provider::Trae,
        Provider::Traecli,
    ];

    #[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize)]
    #[serde(rename_all = "camelCase")]
    pub enum State {
        Installed,
        Outdated,
        Missing,
        Unreadable,
    }

    fn env_dir(name: &str) -> Option<PathBuf> {
        std::env::var_os(name)
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
    }

    pub fn own_name(app: &str) -> String {
        if crate::legacy::is_legacy(app) {
            format!("vorssaint-{app}")
        } else {
            format!("openbar-{app}")
        }
    }

    pub fn gemini_settings(home: &Path) -> PathBuf {
        env_dir("GEMINI_CLI_HOME")
            .unwrap_or_else(|| home.to_owned())
            .join(".gemini")
            .join("settings.json")
    }

    pub fn copilot_folder(home: &Path) -> PathBuf {
        env_dir("COPILOT_HOME").unwrap_or_else(|| home.join(".copilot"))
    }

    pub fn copilot_hooks(home: &Path, app: &str) -> PathBuf {
        copilot_folder(home)
            .join("hooks")
            .join(format!("{}.json", own_name(app)))
    }

    pub fn cursor_hooks(home: &Path) -> PathBuf {
        home.join(".cursor").join("hooks.json")
    }

    /// OpenCode reads `~/.config/opencode` on Windows too.
    pub fn opencode_folder(home: &Path) -> PathBuf {
        env_dir("XDG_CONFIG_HOME")
            .unwrap_or_else(|| home.join(".config"))
            .join("opencode")
    }

    pub fn opencode_plugin(home: &Path, app: &str) -> PathBuf {
        opencode_folder(home)
            .join("plugins")
            .join(format!("{}.js", own_name(app)))
    }

    pub fn pi_folder(home: &Path) -> PathBuf {
        env_dir("PI_CODING_AGENT_DIR").unwrap_or_else(|| home.join(".pi").join("agent"))
    }

    pub fn pi_extension(home: &Path, app: &str) -> PathBuf {
        pi_folder(home)
            .join("extensions")
            .join(format!("{}.js", own_name(app)))
    }

    /// Amp's config folder: `amp` in `XDG_CONFIG_HOME`, or in `~/.config`
    /// (`%USERPROFILE%\.config` on Windows), as on every system Amp runs on (#312).
    pub fn amp_folder(home: &Path) -> PathBuf {
        env_dir("XDG_CONFIG_HOME")
            .unwrap_or_else(|| home.join(".config"))
            .join("amp")
    }

    /// The island's plugin in Amp's plugins folder, named after the app.
    pub fn amp_plugin(home: &Path, app: &str) -> PathBuf {
        amp_folder(home)
            .join("plugins")
            .join(format!("{}.js", own_name(app)))
    }

    /// The folders Amp makes once it ran, which say the `amp` found is Amp's.
    pub fn amp_traces(home: &Path) -> Vec<PathBuf> {
        let cache = env_dir("XDG_CACHE_HOME").unwrap_or_else(|| home.join(".cache"));
        vec![amp_folder(home), cache.join("amp"), home.join(".amp")]
    }

    pub fn vibe_hooks(home: &Path) -> PathBuf {
        env_dir("VIBE_HOME")
            .unwrap_or_else(|| home.join(".vibe"))
            .join("hooks.toml")
    }

    /// Grok CLI's folder: `GROK_HOME`, or `~/.grok` (`%USERPROFILE%\.grok`).
    pub fn grok_folder(home: &Path) -> PathBuf {
        env_dir("GROK_HOME").unwrap_or_else(|| home.join(".grok"))
    }

    /// Kiro CLI's folder: `KIRO_HOME`, or `~/.kiro` (`%USERPROFILE%\.kiro`). The
    /// Kiro IDE keeps its files there too, so only its command says it is here.
    pub fn kiro_folder(home: &Path) -> PathBuf {
        env_dir("KIRO_HOME").unwrap_or_else(|| home.join(".kiro"))
    }

    /// The island's own hooks file in Kiro CLI's global `hooks` folder.
    pub fn kiro_hooks(home: &Path, app: &str) -> PathBuf {
        kiro_folder(home)
            .join("hooks")
            .join(format!("{}.json", own_name(app)))
    }

    pub fn grok_hooks(home: &Path, app: &str) -> PathBuf {
        grok_folder(home)
            .join("hooks")
            .join(format!("{}.json", own_name(app)))
    }

    /// Qwen Code's folder: `QWEN_HOME`, or `~/.qwen` (`%USERPROFILE%\.qwen`).
    pub fn qwen_folder(home: &Path) -> PathBuf {
        env_dir("QWEN_HOME").unwrap_or_else(|| home.join(".qwen"))
    }

    pub fn qwen_settings(home: &Path) -> PathBuf {
        qwen_folder(home).join("settings.json")
    }

    /// Devin CLI keeps its user config in `%APPDATA%\devin` on Windows, and
    /// in `$XDG_CONFIG_HOME/devin` (`~/.config/devin`) elsewhere.
    pub fn devin_config(home: &Path) -> PathBuf {
        let base = if cfg!(windows) {
            env_dir("APPDATA").unwrap_or_else(|| home.join("AppData").join("Roaming"))
        } else {
            env_dir("XDG_CONFIG_HOME").unwrap_or_else(|| home.join(".config"))
        };
        base.join("devin").join("config.json")
    }

    /// ZCode's CLI config, read by `zcode` and by the runtime its desktop
    /// app starts alike, in the same place on every system.
    pub fn zcode_config(home: &Path) -> PathBuf {
        home.join(".zcode").join("cli").join("config.json")
    }

    /// Where ZCode's desktop app is put: the per-user install on Windows,
    /// the packages' folders on Linux.
    fn zcode_apps(home: &Path) -> Vec<PathBuf> {
        if cfg!(windows) {
            vec![
                std::env::var_os("LOCALAPPDATA")
                    .map(PathBuf::from)
                    .unwrap_or_else(|| home.join("AppData").join("Local"))
                    .join("Programs")
                    .join("ZCode")
                    .join("ZCode.exe"),
            ]
        } else {
            vec![
                PathBuf::from("/opt/ZCode/zcode"),
                PathBuf::from("/opt/ZCode/ZCode"),
                PathBuf::from("/usr/share/zcode/zcode"),
            ]
        }
    }

    /// Codex's own home, `CODEX_HOME` or `~/.codex`, which the island hears
    /// through Codex's app-server.
    pub fn codex_home(home: &Path) -> PathBuf {
        env_dir("CODEX_HOME").unwrap_or_else(|| home.join(".codex"))
    }

    /// The folder whose presence says the agent was used here, and the one
    /// the Hooks page shows for its own row (#236).
    pub fn agent_folder(provider: Provider, home: &Path) -> Option<PathBuf> {
        Some(match provider {
            Provider::Codex => codex_home(home),
            Provider::Gemini => gemini_settings(home).parent()?.to_path_buf(),
            Provider::Copilot => copilot_folder(home),
            Provider::Opencode => opencode_folder(home),
            Provider::Cursor => home.join(".cursor"),
            Provider::Pi => pi_folder(home),
            Provider::Vibe => vibe_hooks(home).parent()?.to_path_buf(),
            Provider::Devin => devin_config(home).parent()?.to_path_buf(),
            Provider::Antigravity => antigravity_hooks(home).parent()?.to_path_buf(),
            Provider::Grok => grok_folder(home),
            Provider::Zcode => zcode_config(home).parent()?.to_path_buf(),
            Provider::Hermes => super::super::hermes::home(home),
            Provider::Qwen => qwen_folder(home),
            Provider::Droid => super::super::droid::folder(home),
            Provider::Cline => super::super::cline::folder(home),
            Provider::Goose => {
                super::super::goose::data_folder(home, &super::super::goose::process_env)
            }
            Provider::Kimi => super::super::kimi::folder(home),
            Provider::Kiro => kiro_folder(home),
            Provider::Openclaw => super::super::openclaw::folder(home),
            // Aider keeps its caches and analytics in ~/.aider.
            Provider::Aider => home.join(".aider"),
            Provider::Amp => amp_folder(home),
            Provider::Deepseek => super::super::deepseek::folder(home),
            Provider::Codebuddy => super::super::codebuddy::folder(home),
            Provider::Commandcode => super::super::commandcode::folder(home),
            Provider::Minimax => super::super::minimax::folder(home),
            Provider::Mimo => super::super::mimo::folder(home),
            Provider::Ohmypi => super::super::ohmypi::folder(home),
            Provider::Qoder => super::super::qoder::folder(home),
            Provider::Kilo => super::super::kilo::folder(home),
            Provider::Trae => super::super::trae::ide_folder(home),
            Provider::Traecli => super::super::trae::cli_folder(home),
            Provider::Claude | Provider::Custom => return None,
        })
    }

    /// The agent's hook file in a config folder the person added (#236): the
    /// folder Gemini keeps as `.gemini`, Copilot's `COPILOT_HOME`, Pi's
    /// `PI_CODING_AGENT_DIR`, Vibe's `VIBE_HOME`, a `CODEX_HOME`, a `GROK_HOME`,
    /// a `QWEN_HOME`, a `CODEBUDDY_CONFIG_DIR`, a `MINIMAX_DATA_DIR`, a MiMo Code
    /// config folder, a `QODER_CONFIG_DIR` (Qoder CN's `.qoder-cn`, QoderWork's
    /// `.qoderwork`), a `KILO_CONFIG_DIR`, TRAE CN's `.trae-cn`, a `TRAECLI_HOME`.
    pub fn file_in(provider: Provider, folder: &Path, app: &str) -> Option<PathBuf> {
        Some(match provider {
            Provider::Gemini => folder.join("settings.json"),
            Provider::Copilot => folder.join("hooks").join(format!("{}.json", own_name(app))),
            Provider::Pi => folder
                .join("extensions")
                .join(format!("{}.js", own_name(app))),
            Provider::Vibe => folder.join("hooks.toml"),
            Provider::Codex => folder.join("hooks.json"),
            Provider::Grok => folder.join("hooks").join(format!("{}.json", own_name(app))),
            Provider::Qwen | Provider::Codebuddy | Provider::Qoder => folder.join("settings.json"),
            Provider::Minimax | Provider::Trae | Provider::Traecli => folder.join("hooks.json"),
            // Droid's `.factory` folder: its hooks.json takes the events it already holds.
            Provider::Droid => folder.join("settings.json"),
            // A `KIMI_CODE_HOME`: its config.toml.
            Provider::Kimi => folder.join("config.toml"),
            // MiMo Code's config folder: the island's own file in its `plugins` folder.
            Provider::Mimo => super::super::mimo::plugin(folder, app),
            // Kilo Code reads the plugins of a `KILO_CONFIG_DIR` beside its own config's (#315).
            Provider::Kilo => super::super::kilo::plugin(folder, app),
            _ => return None,
        })
    }

    /// The agent's hook file: in `folder` when one is given, else where the
    /// agent reads it by default; None for an agent with nothing installed.
    pub fn file(
        provider: Provider,
        home: &Path,
        app: &str,
        folder: Option<&Path>,
    ) -> Option<PathBuf> {
        match folder {
            Some(folder) => file_in(provider, folder, app),
            None => {
                crate::diagnostics::hook_records::hook_file(provider, home, app).map(|(f, _)| f)
            }
        }
    }

    /// A short name for a config folder, which its hooks carry so the island
    /// knows which folder a session runs from without writing the path into
    /// a command (#236).
    pub fn folder_tag(folder: &Path) -> String {
        use sha2::{Digest, Sha256};
        let digest = Sha256::digest(crate::sessions::accounts::canonical(folder).as_bytes());
        digest[..6].iter().map(|b| format!("{b:02x}")).collect()
    }

    /// Antigravity's global hooks, read by its app, its IDE and `agy` alike,
    /// in the same place on every system.
    pub fn antigravity_hooks(home: &Path) -> PathBuf {
        home.join(".gemini").join("config").join("hooks.json")
    }

    /// Where Antigravity's app and IDE are put: the per-user installs on
    /// Windows, the packages' folders on Linux.
    pub(super) fn antigravity_apps(home: &Path) -> Vec<PathBuf> {
        if cfg!(windows) {
            let local = std::env::var_os("LOCALAPPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|| home.join("AppData").join("Local"))
                .join("Programs");
            vec![
                local.join("Antigravity").join("Antigravity.exe"),
                local.join("Antigravity IDE").join("Antigravity IDE.exe"),
            ]
        } else {
            vec![
                PathBuf::from("/usr/share/antigravity/antigravity"),
                PathBuf::from("/usr/share/antigravity-ide/antigravity-ide"),
                PathBuf::from("/opt/Antigravity/antigravity"),
                // The app's own package, apart from the IDE's (Antigravity 2.42.0).
                PathBuf::from("/opt/Antigravity/antigravity-app"),
                PathBuf::from("/opt/Antigravity IDE/antigravity-ide"),
                // Arch's package of the IDE.
                PathBuf::from("/opt/antigravity-ide/antigravity-ide"),
            ]
        }
    }

    /// Whether the agent is installed: its command (as New session finds
    /// it), or Cursor's or Antigravity's app; for Pi, its command and the folder Pi makes on
    /// first run, since other tools take the name `pi` too; for Kimi Code, its
    /// `config.toml` too, which the desktop app makes without putting `kimi` on
    /// the PATH (#687). A folder like `.gemini` or `.copilot` is not enough:
    /// other apps make those too.
    pub fn is_present(provider: Provider, home: &Path) -> bool {
        if super::command_name(provider)
            .and_then(crate::agent_usage::agent_executable)
            .is_some()
        {
            // Pi's and Droid's commands have names other tools take too;
            // their own folders say whose they are.
            return match provider {
                Provider::Pi => home.join(".pi").join("agent").is_dir(),
                Provider::Droid => super::super::droid::folder(home).is_dir(),
                // So has Amp's: the folders it makes once it ran say it is Amp.
                Provider::Amp => amp_traces(home).iter().any(|p| p.is_dir()),
                // So has MiMo Code's: where it really lives, the folder it keeps, or its app says it is MiMo's.
                Provider::Mimo => {
                    super::command_name(provider)
                        .and_then(crate::agent_usage::agent_executable)
                        .is_some_and(|p| super::super::mimo::is_mimo(&p))
                        || super::super::mimo::folder(home).is_dir()
                        || super::super::mimo::apps(home).iter().any(|p| p.is_file())
                }
                // So has Kilo Code's (`kilo`, which antirez's editor is called too):
                // where it really lives, the folder it keeps, or its app says it is Kilo's (#315, #640).
                Provider::Kilo => {
                    super::command_name(provider)
                        .and_then(crate::agent_usage::agent_executable)
                        .is_some_and(|p| super::super::kilo::is_kilo(&p))
                        || super::super::kilo::folder(home).is_dir()
                        || super::super::kilo::apps(home).iter().any(|p| p.is_file())
                }
                _ => true,
            };
        }
        if provider == Provider::Antigravity {
            return antigravity_apps(home).iter().any(|p| p.is_file());
        }
        // dsh can sit where Node's version manager put it, and its Desktop app carries its own;
        // the home every dsh makes says it's here (#321).
        if provider == Provider::Deepseek {
            return super::super::deepseek::folder(home).is_dir();
        }
        // Command Code can sit where Node's version manager put it; the folder it makes on
        // first run says it's here (#324).
        if provider == Provider::Commandcode {
            return super::super::commandcode::folder(home).is_dir();
        }
        // Oh My Pi can sit where Bun put it; the folder it makes on first run says it's here (#323).
        if provider == Provider::Ohmypi {
            return super::super::ohmypi::folder(home).is_dir();
        }
        // Qoder CLI can sit where Node's version manager put it; the folder it
        // and the Qoder IDE make on first run says it's here, and so does the
        // IDE, whose agent runs the same hooks as `qodercli` (#318).
        if provider == Provider::Qoder {
            return super::super::qoder::folder(home).is_dir()
                || qoder_apps(home).iter().any(|p| p.is_file());
        }
        // The TRAE IDE, whose SOLO mode and Agent window run the same agent:
        // by its app, never by `.trae` alone, which TRAE CLI makes too (#317).
        if provider == Provider::Trae {
            return trae_apps(home).iter().any(|p| p.is_file());
        }
        // TRAE CLI's installer keeps it in its own folder, which it makes on first run (#317).
        if provider == Provider::Traecli {
            return super::super::trae::cli_folder(home).is_dir();
        }
        // OpenClaw's command can sit where Node's version manager put it; the config its setup makes says it's there.
        if provider == Provider::Openclaw {
            return super::super::openclaw::config(home).is_file();
        }
        // The Kimi Code app keeps its own runtime and puts no `kimi` on the
        // PATH; the `config.toml` it writes (in `KIMI_CODE_HOME` or
        // `~/.kimi-code`) says it ran here, never made by asking (#687).
        if provider == Provider::Kimi {
            return super::super::kimi::config(home).is_file();
        }
        if provider == Provider::Zcode {
            return zcode_apps(home).iter().any(|p| p.is_file());
        }
        // Goose's app carries its own `goose`; the store either one keeps says Goose is here.
        if provider == Provider::Goose {
            return super::super::goose::database(home, &super::super::goose::process_env)
                .is_file();
        }
        if provider == Provider::Hermes {
            return hermes_apps(home).iter().any(|p| p.is_file());
        }
        // MiniMax's installer keeps every release in its own folder, its launcher in `bin` (#320).
        if provider == Provider::Minimax {
            return super::super::minimax::install_folder(home)
                .join("bin")
                .is_dir();
        }
        // The Xiaomi MiMo app's engine is MiMo Code, which loads the same plugins (#322).
        if provider == Provider::Mimo {
            return super::super::mimo::apps(home).iter().any(|p| p.is_file());
        }
        // Kilo Code's extensions carry their own `kilo`, and the CLI can sit where Node's
        // version manager put it; the config folder each makes on first run says it's here (#315).
        // Kilo Desktop reads its plugins as it starts, so the app itself says so before its first run (#640).
        if provider == Provider::Kilo {
            return super::super::kilo::folder(home).is_dir()
                || super::super::kilo::apps(home).iter().any(|p| p.is_file());
        }
        // The CodeBuddy IDE's agent runs the same hooks as `codebuddy` (#319).
        if provider == Provider::Codebuddy {
            return codebuddy_apps(home).iter().any(|p| p.is_file());
        }
        provider == Provider::Cursor && cursor_apps(home).iter().any(|p| p.is_file())
    }

    /// Where the CodeBuddy IDE is put: its per-user install on Windows. It
    /// has no Linux build; `codebuddy` itself is found as a command there.
    fn codebuddy_apps(home: &Path) -> Vec<PathBuf> {
        if cfg!(windows) {
            let local = std::env::var_os("LOCALAPPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|| home.join("AppData").join("Local"));
            vec![
                local
                    .join("Programs")
                    .join("CodeBuddy")
                    .join("CodeBuddy.exe"),
                local
                    .join("Programs")
                    .join("CodeBuddy CN")
                    .join("CodeBuddy CN.exe"),
            ]
        } else {
            Vec::new()
        }
    }

    /// Where the Qoder IDE is put: its per-user install on Windows. On Linux
    /// the folder it makes, or `qodercli` itself, says Qoder is here.
    fn qoder_apps(home: &Path) -> Vec<PathBuf> {
        if cfg!(windows) {
            let local = std::env::var_os("LOCALAPPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|| home.join("AppData").join("Local"));
            qoder_apps_in(&local)
        } else {
            Vec::new()
        }
    }

    /// The Qoder IDE's programs under a Windows `%LOCALAPPDATA%`. Since 1.43
    /// both its installer's folder and the program are "Qoder IDE" (product.json
    /// win32DirName, win32ExecutableName); the only Qoder.exe left in there is
    /// the language server, deep in resources.
    pub(super) fn qoder_apps_in(local: &Path) -> Vec<PathBuf> {
        vec![
            local.join("Programs").join("Qoder").join("Qoder.exe"),
            local
                .join("Programs")
                .join("Qoder IDE")
                .join("Qoder IDE.exe"),
        ]
    }

    /// Where the TRAE IDE is put: its per-user install on Windows, TRAE CN's
    /// too; the package's folder on Linux (#317).
    fn trae_apps(home: &Path) -> Vec<PathBuf> {
        if cfg!(windows) {
            let local = std::env::var_os("LOCALAPPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|| home.join("AppData").join("Local"))
                .join("Programs");
            vec![
                local.join("Trae").join("Trae.exe"),
                local.join("Trae CN").join("Trae CN.exe"),
            ]
        } else {
            vec![
                PathBuf::from("/usr/share/trae/trae"),
                PathBuf::from("/usr/bin/trae"),
            ]
        }
    }

    /// Where Hermes's app is put: its per-user install on Windows, the
    /// packages' folders on Linux. Its Windows Store package has no path to
    /// look at; `hermes` itself is found as a command.
    fn hermes_apps(home: &Path) -> Vec<PathBuf> {
        if cfg!(windows) {
            let local = std::env::var_os("LOCALAPPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|| home.join("AppData").join("Local"));
            vec![
                local.join("Programs").join("Hermes").join("Hermes.exe"),
                local.join("Programs").join("hermes").join("Hermes.exe"),
            ]
        } else {
            vec![
                PathBuf::from("/opt/Hermes/hermes-desktop"),
                PathBuf::from("/usr/lib/hermes-desktop/hermes-desktop"),
            ]
        }
    }

    /// Where Cursor's app is put: the per-user install on Windows, the
    /// packages' folders on Linux.
    fn cursor_apps(home: &Path) -> Vec<PathBuf> {
        if cfg!(windows) {
            vec![
                std::env::var_os("LOCALAPPDATA")
                    .map(PathBuf::from)
                    .unwrap_or_else(|| home.join("AppData").join("Local"))
                    .join("Programs")
                    .join("cursor")
                    .join("Cursor.exe"),
            ]
        } else {
            vec![
                PathBuf::from("/usr/share/cursor/cursor"),
                PathBuf::from("/opt/Cursor/cursor"),
                PathBuf::from("/opt/cursor/cursor"),
            ]
        }
    }

    /// What keeping the hooks in step asks (AgentHookInstaller.plan): each
    /// found agent whose switch is on gets its hooks or an update; one whose
    /// switch is off has the island's taken out. An unreadable file is left alone.
    pub fn plan(
        found: &[Provider],
        hidden: &std::collections::HashSet<Provider>,
        state: impl Fn(Provider) -> State,
    ) -> (Vec<Provider>, Vec<Provider>) {
        use crate::diagnostics::hook_records::derive;
        plan_with(
            found,
            hidden,
            |p| derive(state(p), None, None),
            &std::collections::HashSet::new(),
            true,
        )
    }

    /// The same, once the records say more (#236): hooks the island put in
    /// that someone took out come back only while lost hooks are put back
    /// by themselves, hooks changed by hand are the person's, and an agent
    /// the person pressed Remove for on the Hooks page is left as it is.
    pub fn plan_with(
        found: &[Provider],
        hidden: &std::collections::HashSet<Provider>,
        state: impl Fn(Provider) -> crate::diagnostics::hook_records::State,
        opted_out: &std::collections::HashSet<Provider>,
        repair: bool,
    ) -> (Vec<Provider>, Vec<Provider>) {
        use crate::diagnostics::hook_records::State as Derived;
        let mut install = Vec::new();
        let mut remove = Vec::new();
        for provider in Provider::INSTALLED_AGENTS {
            let now = state(provider);
            if !hidden.contains(&provider) {
                if !found.contains(&provider) || opted_out.contains(&provider) {
                    continue;
                }
                match now {
                    Derived::Missing | Derived::Outdated => install.push(provider),
                    Derived::RemovedByHand if repair => install.push(provider),
                    _ => {}
                }
            } else if matches!(
                now,
                Derived::Installed | Derived::Outdated | Derived::ChangedByHand
            ) {
                remove.push(provider);
            }
        }
        (install, remove)
    }

    /// The agents found that `plan_with` neither connects nor finds
    /// connected: switched off, or their hooks taken out or changed by the
    /// person.
    pub fn left_alone(
        found: &[Provider],
        hidden: &std::collections::HashSet<Provider>,
        state: impl Fn(Provider) -> crate::diagnostics::hook_records::State,
        opted_out: &std::collections::HashSet<Provider>,
        repair: bool,
    ) -> Vec<Provider> {
        use crate::diagnostics::hook_records::State as Derived;
        let (install, _) = plan_with(found, hidden, &state, opted_out, repair);
        found
            .iter()
            .copied()
            .filter(|p| {
                !install.contains(p)
                    && !matches!(state(*p), Derived::Installed | Derived::Unreadable)
            })
            .collect()
    }

    /// The hook for one event: this app, quoted with forward slashes, run
    /// by PowerShell (Gemini CLI and Cursor on Windows); elsewhere they run
    /// it with `bash -c` or `sh -c`, so the path goes in single quotes.
    pub fn command(provider: Provider, event: &str, exe: &Path, app: &str) -> String {
        command_via(provider, event, exe, app, None)
    }

    /// The hook's arguments after the program; `via` names the config
    /// folder (Codex) or the tool the hook was written for (#236).
    fn arguments_via(provider: Provider, event: &str, app: &str, via: Option<&str>) -> String {
        let continues = if provider == Provider::Cursor && CURSOR_CONTINUES.contains(&event) {
            " --continue"
        } else {
            ""
        };
        let via = via
            .filter(|v| super::is_tag(v))
            .map(|v| format!(" --via {v}"))
            .unwrap_or_default();
        format!(
            "--hook --agent {} --event {event}{continues}{via} {}",
            provider.key(),
            claude::marker(app)
        )
    }

    pub fn command_via(
        provider: Provider,
        event: &str,
        exe: &Path,
        app: &str,
        via: Option<&str>,
    ) -> String {
        let arguments = arguments_via(provider, event, app, via);
        if cfg!(windows) {
            let path = exe.to_string_lossy().replace('\\', "/");
            // PowerShell doesn't wait for a windowed program whose output
            // isn't piped: Gemini CLI's shell then quits at once, and the
            // island, finding no agent above the hook, drops the session.
            // Piping it makes PowerShell wait (#417).
            let waits = if provider == Provider::Gemini {
                " | Write-Output"
            } else {
                ""
            };
            format!("& \"{path}\" {arguments}{waits}")
        } else {
            let path = exe.to_string_lossy().replace('\'', "'\\''");
            format!("'{path}' {arguments}")
        }
    }

    /// The hook for Mistral Vibe and Devin CLI, whose shell on Windows may be
    /// Git Bash, PowerShell or cmd: this app's path with no quotes (its short
    /// form when the path has a space), which each of them runs as it is.
    /// A path that keeps a space even so falls back to PowerShell's form.
    pub fn portable_command(provider: Provider, event: &str, exe: &Path, app: &str) -> String {
        portable_command_via(provider, event, exe, app, None)
    }

    pub fn portable_command_via(
        provider: Provider,
        event: &str,
        exe: &Path,
        app: &str,
        via: Option<&str>,
    ) -> String {
        let path = short_path(exe).to_string_lossy().replace('\\', "/");
        if path.contains(char::is_whitespace) {
            return command_via(provider, event, exe, app, via);
        }
        format!("{path} {}", arguments_via(provider, event, app, via))
    }

    /// The hook for Google Antigravity, which runs it with `cmd /c` on
    /// Windows and `sh -c` elsewhere: the portable form there, and the path
    /// in single quotes here. The app itself prints Antigravity's answer
    /// (hooks::transport::fixed_answer).
    pub fn antigravity_command(event: &str, exe: &Path, app: &str) -> String {
        if cfg!(windows) {
            return portable_command(Provider::Antigravity, event, exe, app);
        }
        let path = exe.to_string_lossy().replace('\'', "'\\''");
        format!(
            "'{path}' --hook --agent {} --event {event} {}",
            Provider::Antigravity.key(),
            claude::marker(app)
        )
    }

    /// The island's named hook in Antigravity's hooks.json: every event's
    /// command, the tool events in a group matching every tool.
    pub fn antigravity_entry(exe: &Path, app: &str) -> Value {
        let mut entry = Map::new();
        for event in ANTIGRAVITY_EVENTS {
            let handler = json!({
                "type": "command",
                "timeout": EVENT_TIMEOUT,
                "command": antigravity_command(event, exe, app),
            });
            let value = if ANTIGRAVITY_TOOL_EVENTS.contains(&event) {
                json!([{ "matcher": "*", "hooks": [handler] }])
            } else {
                json!([handler])
            };
            entry.insert(event.to_owned(), value);
        }
        Value::Object(entry)
    }

    /// The hooks.json without the island's named hooks: every top-level
    /// entry one of whose commands carries the marker, whatever it is called.
    pub fn antigravity_removing(settings: &Value, app: &str) -> Value {
        fn carries(value: &Value, marker: &str) -> bool {
            match value {
                Value::Object(object) => {
                    object
                        .get("command")
                        .and_then(Value::as_str)
                        .is_some_and(|c| c.contains(marker))
                        || object.values().any(|v| carries(v, marker))
                }
                Value::Array(list) => list.iter().any(|v| carries(v, marker)),
                _ => false,
            }
        }
        let marker = claude::marker(app);
        match settings {
            Value::Object(object) => Value::Object(
                object
                    .iter()
                    .filter(|(_, v)| !carries(v, &marker))
                    .map(|(k, v)| (k.clone(), v.clone()))
                    .collect(),
            ),
            _ => json!({}),
        }
    }

    pub fn antigravity_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        let mut settings = antigravity_removing(settings, app);
        if let Some(object) = settings.as_object_mut() {
            object.insert(own_name(app), antigravity_entry(exe, app));
        }
        settings
    }

    /// The 8.3 form of a path, where Windows keeps one.
    fn short_path(path: &Path) -> PathBuf {
        #[cfg(windows)]
        {
            use std::os::windows::ffi::{OsStrExt, OsStringExt};
            use windows::Win32::Storage::FileSystem::GetShortPathNameW;
            use windows::core::PCWSTR;
            let wide: Vec<u16> = path.as_os_str().encode_wide().chain(Some(0)).collect();
            let mut buffer = vec![0u16; 1024];
            let length =
                unsafe { GetShortPathNameW(PCWSTR(wide.as_ptr()), Some(&mut buffer)) } as usize;
            if length > 0 && length < buffer.len() {
                return PathBuf::from(std::ffi::OsString::from_wide(&buffer[..length]));
            }
        }
        path.to_path_buf()
    }

    /// Copilot runs an executable directly, with no shell between.
    pub fn copilot_file(exe: &Path, app: &str) -> Vec<u8> {
        let path = exe.to_string_lossy().into_owned();
        let mut hooks = Map::new();
        for event in COPILOT_EVENTS {
            hooks.insert(
                event.to_owned(),
                json!([{
                    "type": "command",
                    "exec": path,
                    "args": ["--hook", "--agent", "copilot", "--event", event, "--marker", claude::marker_name(app), "--app", app],
                    "timeoutSec": EVENT_TIMEOUT,
                }]),
            );
        }
        let mut data =
            serde_json::to_vec_pretty(&json!({ "version": 1, "hooks": hooks })).unwrap_or_default();
        data.push(b'\n');
        data
    }

    /// Grok CLI's hooks file of the island's own: every event's command in
    /// a group with no matcher. On Windows Grok runs a command with
    /// arguments through PowerShell (or Git Bash), which both take the
    /// portable form.
    pub fn grok_file(exe: &Path, app: &str) -> Vec<u8> {
        let mut hooks = Map::new();
        for event in GROK_EVENTS {
            hooks.insert(
                event.to_owned(),
                json!([{ "hooks": [{
                    "type": "command",
                    "timeout": EVENT_TIMEOUT,
                    "command": portable_command(Provider::Grok, event, exe, app),
                }] }]),
            );
        }
        let mut data = serde_json::to_vec_pretty(&json!({ "hooks": hooks })).unwrap_or_default();
        data.push(b'\n');
        data
    }

    /// Kiro CLI's hooks file of the island's own, in its standalone hook
    /// format (kiro.dev/docs/hooks): a hook for each event, tool events with
    /// the matcher that takes every tool. Only the permission hook waits, as
    /// long as Claude Code's does; Kiro reads timeouts in seconds.
    pub fn kiro_file(exe: &Path, app: &str) -> Vec<u8> {
        let hooks: Vec<Value> = KIRO_EVENTS
            .iter()
            .map(|event| {
                let mut hook = json!({
                    "name": format!("{}-{event}", own_name(app)),
                    "trigger": event,
                    "action": {
                        "type": "command",
                        "command": portable_command(Provider::Kiro, event, exe, app),
                    },
                    "timeout": if *event == "PermissionRequest" {
                        claude::PERMISSION_TIMEOUT
                    } else {
                        EVENT_TIMEOUT
                    },
                    "enabled": true,
                });
                if super::super::kiro::TOOL_EVENTS.contains(event) {
                    hook["matcher"] = json!("*");
                }
                hook
            })
            .collect();
        let mut data = serde_json::to_vec_pretty(&json!({ "version": "v1", "hooks": hooks }))
            .unwrap_or_default();
        data.push(b'\n');
        data
    }

    pub fn opencode_file(endpoint: &str, app: &str) -> Vec<u8> {
        let literal = serde_json::to_string(endpoint).unwrap_or_else(|_| "\"\"".into());
        PLUGIN
            .replace("\"__OPENBAR_SOCKET__\"", &literal)
            .replace("__OPENBAR_MARKER__", &claude::marker(app))
            .into_bytes()
    }

    const PLUGIN: &str = include_str!("opencode-plugin.js");
    const PI_EXTENSION: &str = include_str!("pi-extension.js");
    const AMP_PLUGIN: &str = include_str!("amp-plugin.js");

    /// Amp's plugin, with the endpoint written in (#312).
    pub fn amp_file(endpoint: &str, app: &str) -> Vec<u8> {
        let literal = serde_json::to_string(endpoint).unwrap_or_else(|_| "\"\"".into());
        AMP_PLUGIN
            .replace("\"__OPENBAR_SOCKET__\"", &literal)
            .replace("__OPENBAR_MARKER__", &claude::marker(app))
            .into_bytes()
    }

    pub fn pi_file(endpoint: &str, app: &str) -> Vec<u8> {
        let literal = serde_json::to_string(endpoint).unwrap_or_else(|_| "\"\"".into());
        PI_EXTENSION
            .replace("\"__OPENBAR_SOCKET__\"", &literal)
            .replace("__OPENBAR_MARKER__", &claude::marker(app))
            .into_bytes()
    }

    // MARK: Vibe's hooks.toml

    /// The lines that open and close the island's entries are TOML comments;
    /// on Windows the marker is the hook's arguments, so `#` starts them.
    pub fn vibe_start(app: &str) -> String {
        format!(
            "# {} start: added by the island, removed by it",
            claude::marker(app)
        )
    }

    pub fn vibe_end(app: &str) -> String {
        format!("# {} end", claude::marker(app))
    }

    /// The island's `[[hooks]]` entries between its two marker lines; names
    /// carry the app's own, so two builds never clash.
    pub fn vibe_block(exe: &Path, app: &str) -> String {
        let mut lines = vec![vibe_start(app)];
        for event in VIBE_EVENTS {
            lines.push("[[hooks]]".into());
            lines.push(format!(
                "name = {}",
                toml_string(&format!("{}-{event}", own_name(app)))
            ));
            lines.push(format!("type = {}", toml_string(event)));
            lines.push(format!(
                "command = {}",
                toml_string(&portable_command(Provider::Vibe, event, exe, app))
            ));
            lines.push(format!("timeout = {EVENT_TIMEOUT}.0"));
        }
        lines.push(vibe_end(app));
        lines.join("\n") + "\n"
    }

    /// A TOML basic string.
    pub fn toml_string(text: &str) -> String {
        let mut out = String::from("\"");
        for c in text.chars() {
            match c {
                '"' => out.push_str("\\\""),
                '\\' => out.push_str("\\\\"),
                '\n' => out.push_str("\\n"),
                '\t' => out.push_str("\\t"),
                '\r' => out.push_str("\\r"),
                c if (c as u32) < 0x20 || c as u32 == 0x7F => {
                    out.push_str(&format!("\\u{:04X}", c as u32))
                }
                c => out.push(c),
            }
        }
        out.push('"');
        out
    }

    /// The file without the island's entries; None when it had none.
    pub fn vibe_removing(text: &str, app: &str) -> Option<String> {
        let start = vibe_start(app);
        let end = vibe_end(app);
        let mut lines: Vec<&str> = text.split('\n').collect();
        let mut changed = false;
        while let Some(first) = lines.iter().position(|l| l.trim_end_matches('\r') == start) {
            let last = lines[first..]
                .iter()
                .position(|l| l.trim_end_matches('\r') == end)
                .map(|i| first + i)
                .unwrap_or(lines.len() - 1);
            lines.drain(first..=last);
            changed = true;
        }
        if !changed {
            return None;
        }
        let mut result = lines.join("\n");
        while result.ends_with("\n\n") {
            result.pop();
        }
        Some(if result.trim().is_empty() {
            String::new()
        } else {
            result
        })
    }

    /// The file with the island's entries at its end, after the person's own.
    pub fn vibe_installing(text: Option<&str>, exe: &Path, app: &str) -> String {
        let mut base = text
            .map(|t| vibe_removing(t, app).unwrap_or_else(|| t.to_owned()))
            .unwrap_or_default();
        if !base.is_empty() && !base.ends_with('\n') {
            base.push('\n');
        }
        if !base.is_empty() {
            base.push('\n');
        }
        base + &vibe_block(exe, app)
    }

    /// Whether hooks.toml keeps its hooks as an inline array, which the
    /// island's tables can't sit beside, so the file is left alone.
    pub fn vibe_inline(text: &str) -> bool {
        text.lines().any(|line| {
            line.trim()
                .strip_prefix("hooks")
                .is_some_and(|rest| rest.trim_start().starts_with('='))
        })
    }

    fn vibe_text(path: &Path) -> Result<Option<String>, ()> {
        match std::fs::read(path) {
            Ok(data) => String::from_utf8(data).map(Some).map_err(|_| ()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
            Err(_) => Err(()),
        }
    }

    fn groups_hold(settings: &Value, events: &[&str], command: impl Fn(&str) -> String) -> bool {
        let Some(hooks) = settings.get("hooks").and_then(Value::as_object) else {
            return false;
        };
        events.iter().all(|event| {
            hooks
                .get(*event)
                .and_then(Value::as_array)
                .is_some_and(|groups| {
                    groups.iter().any(|g| {
                        g.get("hooks").and_then(Value::as_array).is_some_and(|e| {
                            e.iter().any(|h| {
                                h.get("command").and_then(Value::as_str) == Some(&command(event))
                            })
                        })
                    })
                })
        })
    }

    fn flat_has_any(settings: &Value, app: &str) -> bool {
        let marker = claude::marker(app);
        settings
            .get("hooks")
            .and_then(Value::as_object)
            .is_some_and(|hooks| {
                hooks
                    .values()
                    .filter_map(Value::as_array)
                    .flatten()
                    .any(|h| {
                        h.get("command")
                            .and_then(Value::as_str)
                            .is_some_and(|c| c.contains(&marker))
                    })
            })
    }

    /// Cursor's hooks without the island's; events left empty go too.
    pub fn flat_removing(settings: &Value, app: &str) -> Value {
        let marker = claude::marker(app);
        let mut settings = settings.clone();
        if let Some(hooks) = settings.get_mut("hooks").and_then(Value::as_object_mut) {
            let events: Vec<String> = hooks.keys().cloned().collect();
            for event in events {
                let Some(list) = hooks.get(&event).and_then(Value::as_array) else {
                    continue;
                };
                let kept: Vec<Value> = list
                    .iter()
                    .filter(|h| {
                        !h.get("command")
                            .and_then(Value::as_str)
                            .is_some_and(|c| c.contains(&marker))
                    })
                    .cloned()
                    .collect();
                if kept.len() == list.len() {
                    continue;
                }
                if kept.is_empty() {
                    hooks.remove(&event);
                } else {
                    hooks.insert(event, Value::Array(kept));
                }
            }
        }
        settings
    }

    pub fn gemini_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        let mut settings = claude::removing(settings, app);
        if !settings.is_object() {
            settings = json!({});
        }
        let object = settings.as_object_mut().unwrap();
        let hooks = object.entry("hooks").or_insert_with(|| json!({}));
        if !hooks.is_object() {
            *hooks = json!({});
        }
        let hooks = hooks.as_object_mut().unwrap();
        for event in GEMINI_EVENTS {
            let entry = json!({
                "type": "command",
                "name": "openbar",
                "timeout": EVENT_TIMEOUT * 1000,
                "command": command(Provider::Gemini, event, exe, app),
            });
            let list = hooks.entry(event).or_insert_with(|| json!([]));
            if let Some(list) = list.as_array_mut() {
                list.push(json!({ "hooks": [entry] }));
            }
        }
        settings
    }

    pub fn cursor_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        let mut settings = flat_removing(settings, app);
        if !settings.is_object() {
            settings = json!({});
        }
        let object = settings.as_object_mut().unwrap();
        object.entry("version").or_insert(json!(1));
        let hooks = object.entry("hooks").or_insert_with(|| json!({}));
        if !hooks.is_object() {
            *hooks = json!({});
        }
        let hooks = hooks.as_object_mut().unwrap();
        for event in CURSOR_EVENTS {
            let entry = json!({ "command": command(Provider::Cursor, event, exe, app), "timeout": EVENT_TIMEOUT });
            let list = hooks.entry(event).or_insert_with(|| json!([]));
            if let Some(list) = list.as_array_mut() {
                list.push(entry);
            }
        }
        settings
    }

    pub fn state(provider: Provider, home: &Path, exe: &Path, endpoint: &str, app: &str) -> State {
        state_in(provider, home, exe, endpoint, app, None)
    }

    /// The state of the agent's hooks where it reads them by default, or in
    /// `folder`, one the person added (#236).
    pub fn state_in(
        provider: Provider,
        home: &Path,
        exe: &Path,
        endpoint: &str,
        app: &str,
        folder: Option<&Path>,
    ) -> State {
        let Some(path) = file(provider, home, app, folder) else {
            return State::Missing;
        };
        let read = |path: &Path| claude::read(path);
        match provider {
            Provider::Gemini => match read(&path) {
                Ok(s) => groups_state(&s, &GEMINI_EVENTS, app, |e| {
                    command(Provider::Gemini, e, exe, app)
                }),
                Err(_) => State::Unreadable,
            },
            Provider::Cursor => match read(&path) {
                Ok(s) => {
                    let current = CURSOR_EVENTS.iter().all(|event| {
                        s.pointer(&format!("/hooks/{event}"))
                            .and_then(Value::as_array)
                            .is_some_and(|l| {
                                l.iter().any(|h| {
                                    h.get("command").and_then(Value::as_str)
                                        == Some(&command(Provider::Cursor, event, exe, app))
                                })
                            })
                    });
                    if current {
                        State::Installed
                    } else if flat_has_any(&s, app) {
                        State::Outdated
                    } else {
                        State::Missing
                    }
                }
                Err(_) => State::Unreadable,
            },
            Provider::Copilot => own_state(&path, &copilot_file(exe, app)),
            Provider::Grok => own_state(&path, &grok_file(exe, app)),
            Provider::Kiro => own_state(&path, &kiro_file(exe, app)),
            Provider::Openclaw => match openclaw_state_folder(&path) {
                Some(folder) => super::super::openclaw::state(
                    &folder,
                    &super::super::openclaw::config(home),
                    endpoint,
                    app,
                ),
                None => State::Missing,
            },
            Provider::Opencode => own_state(&path, &opencode_file(endpoint, app)),
            Provider::Pi => own_state(&path, &pi_file(endpoint, app)),
            Provider::Amp => own_state(&path, &amp_file(endpoint, app)),
            Provider::Commandcode => {
                own_state(&path, &super::super::commandcode::source(endpoint, app))
            }
            Provider::Mimo => own_state(&path, &super::super::mimo::source(endpoint, app)),
            Provider::Kilo => super::super::kilo::state(&kilo_folder(home, folder), endpoint, app),
            Provider::Ohmypi => own_state(&path, &super::super::ohmypi::source(endpoint, app)),
            Provider::Deepseek => match path.parent() {
                Some(folder) => super::super::deepseek::state(folder, endpoint, app),
                None => State::Missing,
            },
            Provider::Vibe => match vibe_text(&path) {
                Ok(None) => State::Missing,
                Ok(Some(text)) if text.contains(&vibe_block(exe, app)) => State::Installed,
                Ok(Some(text)) if text.contains(&claude::marker(app)) => State::Outdated,
                Ok(Some(text)) if vibe_inline(&text) => State::Unreadable,
                Ok(Some(_)) => State::Missing,
                Err(_) => State::Unreadable,
            },
            Provider::Kimi => match vibe_text(&path) {
                Ok(text) => super::super::kimi::state(text.as_deref(), exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Devin => match read(&path) {
                Ok(s) => groups_state(&s, &DEVIN_EVENTS, app, |e| {
                    portable_command(Provider::Devin, e, exe, app)
                }),
                Err(_) => State::Unreadable,
            },
            Provider::Zcode => match read(&path) {
                Ok(s) => zcode_state(&s, exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Qwen => match read(&path) {
                Ok(s) => qwen_state(&s, exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Codebuddy => match read(&path) {
                Ok(s) => codebuddy_state(&s, exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Minimax => match read(&path) {
                Ok(s) => minimax_state(&s, exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Qoder => match read(&path) {
                Ok(s) => qoder_state(&s, exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Trae | Provider::Traecli => match read(&path) {
                Ok(s) => trae_state(provider, &s, exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Droid => match path.parent() {
                Some(folder) => {
                    super::super::droid::state(folder, exe, app).unwrap_or(State::Unreadable)
                }
                None => State::Missing,
            },
            Provider::Hermes => match vibe_text(&path) {
                Ok(None) => State::Missing,
                Ok(Some(text)) => super::super::hermes::state(&text, exe, app),
                Err(_) => State::Unreadable,
            },
            Provider::Antigravity => match read(&path) {
                Ok(s) if s.get(own_name(app)) == Some(&antigravity_entry(exe, app)) => {
                    State::Installed
                }
                Ok(s) if antigravity_removing(&s, app) != s && s.is_object() => State::Outdated,
                Ok(_) => State::Missing,
                Err(_) => State::Unreadable,
            },
            Provider::Codex => {
                let Some(folder) = folder else {
                    return State::Missing;
                };
                let tag = folder_tag(folder);
                match read(&path) {
                    Ok(s) => groups_state(&s, &CODEX_EVENTS, app, |e| {
                        portable_command_via(Provider::Codex, e, exe, app, Some(&tag))
                    }),
                    Err(_) => State::Unreadable,
                }
            }
            Provider::Claude
            | Provider::Cline
            | Provider::Goose
            | Provider::Aider
            | Provider::Custom => State::Missing,
        }
    }

    /// Installed when every event holds the current command; outdated when
    /// some other command of the island's is there.
    fn groups_state(
        settings: &Value,
        events: &[&str],
        app: &str,
        command: impl Fn(&str) -> String,
    ) -> State {
        if groups_hold(settings, events, command) {
            State::Installed
        } else if claude::has_any(settings, app) {
            State::Outdated
        } else {
            State::Missing
        }
    }

    /// The island's groups after the person's own; events in `matched` get
    /// a matcher for every tool, as Claude Code and Codex want.
    fn groups_installing(
        settings: &Value,
        events: &[&str],
        app: &str,
        matched: &[&str],
        entry: impl Fn(&str) -> Value,
    ) -> Value {
        let mut settings = claude::removing(settings, app);
        if !settings.is_object() {
            settings = json!({});
        }
        let object = settings.as_object_mut().unwrap();
        let hooks = object.entry("hooks").or_insert_with(|| json!({}));
        if !hooks.is_object() {
            *hooks = json!({});
        }
        let hooks = hooks.as_object_mut().unwrap();
        for event in events {
            let mut group = json!({ "hooks": [entry(event)] });
            if matched.contains(event) {
                group["matcher"] = json!("*");
            }
            let list = hooks.entry(*event).or_insert_with(|| json!([]));
            if !list.is_array() {
                *list = json!([]);
            }
            if let Some(list) = list.as_array_mut() {
                list.push(group);
            }
        }
        settings
    }

    /// Codex's hooks in a Codex home the person added, each naming the folder.
    pub fn codex_installing(settings: &Value, exe: &Path, app: &str, folder: &Path) -> Value {
        let tag = folder_tag(folder);
        groups_installing(settings, &CODEX_EVENTS, app, &CLAUDE_TOOL_EVENTS, |event| {
            // Codex holds SessionEnd to 3 seconds and warns of more.
            json!({
                "type": "command",
                "timeout": if event == "SessionEnd" { 3 } else { EVENT_TIMEOUT },
                "command": portable_command_via(Provider::Codex, event, exe, app, Some(&tag)),
            })
        })
    }

    // MARK: Tools with Claude Code style hooks (#236)

    /// A tool's hooks: Claude Code's events in Claude Code's groups, each
    /// command naming the tool.
    pub fn custom_state(path: &Path, tool: &str, exe: &Path, app: &str) -> State {
        match claude::read(path) {
            Ok(s) => groups_state(&s, &CUSTOM_EVENTS, app, |e| {
                portable_command_via(Provider::Custom, e, exe, app, Some(tool))
            }),
            Err(_) => State::Unreadable,
        }
    }

    pub fn custom_installing(settings: &Value, tool: &str, exe: &Path, app: &str) -> Value {
        groups_installing(
            settings,
            &CUSTOM_EVENTS,
            app,
            &CLAUDE_TOOL_EVENTS,
            |event| {
                json!({
                    "type": "command",
                    "timeout": EVENT_TIMEOUT,
                    "command": portable_command_via(Provider::Custom, event, exe, app, Some(tool)),
                })
            },
        )
    }

    pub fn install_custom(path: &Path, tool: &str, exe: &Path, app: &str) -> Result<(), String> {
        claude::update(path, |s| custom_installing(s, tool, exe, app)).map_err(|e| e.to_string())
    }

    pub fn remove_custom(path: &Path, app: &str) -> Result<(), String> {
        if !path.exists() {
            return Ok(());
        }
        claude::update(path, |s| claude::removing(s, app)).map_err(|e| e.to_string())
    }

    pub fn devin_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        let mut settings = claude::removing(settings, app);
        if !settings.is_object() {
            settings = json!({});
        }
        let object = settings.as_object_mut().unwrap();
        // Devin writes its own file with a version; a new one gets the same.
        object.entry("version").or_insert(json!(1));
        let hooks = object.entry("hooks").or_insert_with(|| json!({}));
        if !hooks.is_object() {
            *hooks = json!({});
        }
        let hooks = hooks.as_object_mut().unwrap();
        for event in DEVIN_EVENTS {
            let entry = json!({
                "type": "command",
                "timeout": EVENT_TIMEOUT,
                "command": portable_command(Provider::Devin, event, exe, app),
            });
            let list = hooks.entry(event).or_insert_with(|| json!([]));
            if let Some(list) = list.as_array_mut() {
                list.push(json!({ "hooks": [entry] }));
            }
        }
        settings
    }

    pub fn own_state(path: &Path, wanted: &[u8]) -> State {
        match std::fs::read(path) {
            Ok(data) if data == wanted => State::Installed,
            Ok(_) => State::Outdated,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => State::Missing,
            Err(_) => State::Unreadable,
        }
    }

    pub fn install(
        provider: Provider,
        home: &Path,
        exe: &Path,
        endpoint: &str,
        app: &str,
    ) -> Result<(), String> {
        install_in(provider, home, exe, endpoint, app, None)
    }

    pub fn install_in(
        provider: Provider,
        home: &Path,
        exe: &Path,
        endpoint: &str,
        app: &str,
        folder: Option<&Path>,
    ) -> Result<(), String> {
        let Some(path) = file(provider, home, app, folder) else {
            return Ok(());
        };
        let failure = |e: claude::Failure| e.to_string();
        match provider {
            Provider::Gemini => {
                claude::update(&path, |s| gemini_installing(s, exe, app)).map_err(failure)
            }
            Provider::Cursor => {
                claude::update(&path, |s| cursor_installing(s, exe, app)).map_err(failure)
            }
            Provider::Copilot => write_own(&path, &copilot_file(exe, app), app),
            Provider::Grok => write_own(&path, &grok_file(exe, app), app),
            Provider::Kiro => write_own(&path, &kiro_file(exe, app), app),
            Provider::Openclaw => match openclaw_state_folder(&path) {
                Some(folder) => super::super::openclaw::install(
                    &folder,
                    &super::super::openclaw::config(home),
                    endpoint,
                    app,
                ),
                None => Ok(()),
            },
            Provider::Opencode => write_own(&path, &opencode_file(endpoint, app), app),
            Provider::Pi => write_own(&path, &pi_file(endpoint, app), app),
            Provider::Amp => write_own(&path, &amp_file(endpoint, app), app),
            // Command Code reads its mods folder at each session's start; the folder is made if it isn't there.
            Provider::Commandcode => write_own(
                &path,
                &super::super::commandcode::source(endpoint, app),
                app,
            ),
            Provider::Mimo => write_own(&path, &super::super::mimo::source(endpoint, app), app),
            // Kilo reads its plugins when its engine starts; the folder is made if it isn't there.
            Provider::Kilo => {
                let kilo = kilo_folder(home, folder);
                let by_hand = kilo != super::super::kilo::folder(home);
                super::super::kilo::install(&kilo, endpoint, app, by_hand)
            }
            // Oh My Pi reads its extensions folder when it starts; the folder is made if it isn't there.
            Provider::Ohmypi => write_own(&path, &super::super::ohmypi::source(endpoint, app), app),
            Provider::Deepseek => match path.parent() {
                Some(folder) => super::super::deepseek::install(folder, endpoint, app),
                None => Ok(()),
            },
            Provider::Vibe => {
                if let Ok(Some(text)) = vibe_text(&path)
                    && vibe_inline(&text)
                {
                    return Err(format!("{} keeps its hooks inline", path.display()));
                }
                claude::update_text(&path, |text| Some(vibe_installing(text, exe, app)))
                    .map_err(failure)
            }
            Provider::Kimi => {
                // Hooks kept as `hooks = [...]` can't take tables beside them: left to the person.
                if let Ok(Some(text)) = vibe_text(&path)
                    && vibe_inline(&text)
                {
                    return Err(format!("{} keeps its hooks inline", path.display()));
                }
                claude::update_text(&path, |text| {
                    Some(super::super::kimi::installing(text, exe, app))
                })
                .map_err(failure)
            }
            Provider::Devin => {
                claude::update(&path, |s| devin_installing(s, exe, app)).map_err(failure)
            }
            Provider::Antigravity => {
                claude::update(&path, |s| antigravity_installing(s, exe, app)).map_err(failure)
            }
            Provider::Zcode => {
                claude::update(&path, |s| zcode_installing(s, exe, app)).map_err(failure)
            }
            Provider::Qwen => {
                claude::update(&path, |s| qwen_installing(s, exe, app)).map_err(failure)
            }
            Provider::Codebuddy => {
                claude::update(&path, |s| codebuddy_installing(s, exe, app)).map_err(failure)
            }
            Provider::Minimax => {
                claude::update(&path, |s| minimax_installing(s, exe, app)).map_err(failure)
            }
            Provider::Qoder => {
                claude::update(&path, |s| qoder_installing(s, exe, app)).map_err(failure)
            }
            Provider::Trae | Provider::Traecli => {
                claude::update(&path, |s| trae_installing(provider, s, exe, app)).map_err(failure)
            }
            Provider::Droid => match path.parent() {
                Some(folder) => super::super::droid::install(folder, exe, app).map_err(failure),
                None => Ok(()),
            },
            Provider::Hermes => {
                use super::super::hermes;
                let entries = hermes::entries(exe, app);
                let marker = claude::marker(app);
                // Hooks written in a form the island can't add to are left to the person.
                if let Ok(Some(text)) = vibe_text(&path)
                    && hermes::yaml::installing(Some(&text), &entries, hermes::TIMEOUT, &marker)
                        .is_err()
                {
                    return Err(format!("{} keeps its hooks inline", path.display()));
                }
                claude::update_text(&path, |text| {
                    hermes::yaml::installing(text, &entries, hermes::TIMEOUT, &marker).ok()
                })
                .map_err(failure)
            }
            Provider::Codex => match folder {
                Some(folder) => claude::update(&path, |s| codex_installing(s, exe, app, folder))
                    .map_err(failure),
                None => Ok(()),
            },
            Provider::Claude
            | Provider::Cline
            | Provider::Goose
            | Provider::Aider
            | Provider::Custom => Ok(()),
        }
    }

    /// The Kilo config folder the person added, else its own.
    fn kilo_folder(home: &Path, folder: Option<&Path>) -> PathBuf {
        folder.map_or_else(|| super::super::kilo::folder(home), Path::to_path_buf)
    }

    pub fn remove(provider: Provider, home: &Path, app: &str) -> Result<(), String> {
        remove_in(provider, home, app, None)
    }

    pub fn remove_in(
        provider: Provider,
        home: &Path,
        app: &str,
        folder: Option<&Path>,
    ) -> Result<(), String> {
        let Some(path) = file(provider, home, app, folder) else {
            return Ok(());
        };
        let failure = |e: claude::Failure| e.to_string();
        match provider {
            Provider::Copilot
            | Provider::Opencode
            | Provider::Pi
            | Provider::Grok
            | Provider::Kiro
            | Provider::Amp
            | Provider::Commandcode
            | Provider::Mimo
            | Provider::Ohmypi => remove_own(&path, app),
            Provider::Kilo => super::super::kilo::remove(&kilo_folder(home, folder), app),
            Provider::Deepseek => match path.parent() {
                Some(folder) => super::super::deepseek::remove(folder, app),
                None => Ok(()),
            },
            Provider::Openclaw => match openclaw_state_folder(&path) {
                Some(folder) => super::super::openclaw::remove(
                    &folder,
                    &super::super::openclaw::config(home),
                    app,
                ),
                None => Ok(()),
            },
            // Its hooks.json may hold the island's entries without a settings.json.
            Provider::Droid => match path.parent() {
                Some(folder) => super::super::droid::remove(folder, app).map_err(failure),
                None => Ok(()),
            },
            _ if !path.exists() => Ok(()),
            Provider::Gemini
            | Provider::Devin
            | Provider::Codex
            | Provider::Qwen
            | Provider::Codebuddy
            | Provider::Qoder => {
                claude::update(&path, |s| claude::removing(s, app)).map_err(failure)
            }
            // MiniMax refuses a file with no `hooks` object: an empty one stays (#320).
            Provider::Minimax => claude::update(&path, |s| {
                let mut out = claude::removing(s, app);
                if let Some(object) = out.as_object_mut() {
                    object
                        .entry("hooks")
                        .or_insert_with(|| Value::Object(Map::new()));
                }
                out
            })
            .map_err(failure),
            Provider::Trae | Provider::Traecli => {
                claude::update(&path, |s| trae_removing(s, app)).map_err(failure)
            }
            Provider::Cursor => claude::update(&path, |s| flat_removing(s, app)).map_err(failure),
            Provider::Vibe | Provider::Kimi => {
                claude::update_text(&path, |text| text.and_then(|t| vibe_removing(t, app)))
                    .map_err(failure)
            }
            Provider::Antigravity => {
                claude::update(&path, |s| antigravity_removing(s, app)).map_err(failure)
            }
            Provider::Zcode => {
                let before = zcode_enabled_before(&path);
                claude::update(&path, |s| zcode_removing(s, app, before)).map_err(failure)
            }
            Provider::Hermes => {
                let marker = claude::marker(app);
                claude::update_text(&path, |text| {
                    text.and_then(|t| super::super::hermes::yaml::removing(t, &marker))
                })
                .map_err(failure)
            }
            Provider::Claude
            | Provider::Cline
            | Provider::Goose
            | Provider::Aider
            | Provider::Custom => Ok(()),
        }
    }

    // MARK: Qwen Code's settings

    /// One of Qwen Code's hooks (AgentQwen.entry). Qwen Code runs a command
    /// hook with cmd on Windows and sh elsewhere: the portable form goes in
    /// both. Its timeout is in seconds, but any value of 1000 or more in
    /// milliseconds, so the permission hook's long wait is in milliseconds.
    pub fn qwen_entry(event: &str, exe: &Path, app: &str) -> Value {
        let timeout = if event == "PermissionRequest" {
            claude::PERMISSION_TIMEOUT * 1000
        } else {
            EVENT_TIMEOUT
        };
        json!({
            "type": "command",
            "name": own_name(app),
            "timeout": timeout,
            "command": portable_command(Provider::Qwen, event, exe, app),
        })
    }

    /// Installed when every event holds the current hook; outdated when some
    /// other hook of the island's is there.
    pub fn qwen_state(settings: &Value, exe: &Path, app: &str) -> State {
        let holds = super::super::qwen::EVENTS.iter().all(|event| {
            let wanted = qwen_entry(event, exe, app);
            settings
                .pointer(&format!("/hooks/{event}"))
                .and_then(Value::as_array)
                .is_some_and(|groups| {
                    groups.iter().any(|g| {
                        g.get("hooks")
                            .and_then(Value::as_array)
                            .is_some_and(|hooks| hooks.contains(&wanted))
                    })
                })
        });
        if holds {
            State::Installed
        } else if claude::has_any(settings, app) {
            State::Outdated
        } else {
            State::Missing
        }
    }

    /// The island's groups after the person's own, tool events matching
    /// every tool. Every other key is left as it was.
    pub fn qwen_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        groups_installing(
            settings,
            &super::super::qwen::EVENTS,
            app,
            &CLAUDE_TOOL_EVENTS,
            |event| qwen_entry(event, exe, app),
        )
    }

    // MARK: MiniMax's hooks.json

    /// One of MiniMax's hooks (AgentMiniMax.entry): its timeout in seconds,
    /// the permission hook's the ten MiniMax allows at most. The portable
    /// form, whatever shell MiniMax runs it with.
    pub fn minimax_entry(event: &str, exe: &Path, app: &str) -> Value {
        let timeout = if event == "PermissionRequest" {
            super::super::minimax::PERMISSION_TIMEOUT
        } else {
            EVENT_TIMEOUT
        };
        json!({
            "type": "command",
            "timeout": timeout,
            "command": portable_command(Provider::Minimax, event, exe, app),
        })
    }

    /// Installed when the file runs and every event holds the current hook;
    /// outdated when some other hook of the island's is there.
    pub fn minimax_state(document: &Value, exe: &Path, app: &str) -> State {
        let holds = document.get("enabled").and_then(Value::as_bool) == Some(true)
            && super::super::minimax::EVENTS.iter().all(|event| {
                let wanted = minimax_entry(event, exe, app);
                document
                    .pointer(&format!("/hooks/{event}"))
                    .and_then(Value::as_array)
                    .is_some_and(|groups| {
                        groups.iter().any(|g| {
                            g.get("hooks")
                                .and_then(Value::as_array)
                                .is_some_and(|hooks| hooks.contains(&wanted))
                        })
                    })
            });
        if holds {
            State::Installed
        } else if claude::has_any(document, app) {
            State::Outdated
        } else {
            State::Missing
        }
    }

    /// The island's hooks after the person's own, the file turned on as
    /// MiniMax's own editor does (`minimax::installing`).
    pub fn minimax_installing(document: &Value, exe: &Path, app: &str) -> Value {
        let marker = claude::marker(app);
        super::super::minimax::installing(
            document,
            &super::super::minimax::EVENTS,
            &|event| minimax_entry(event, exe, app),
            &|entry| {
                entry
                    .get("command")
                    .and_then(Value::as_str)
                    .is_some_and(|c| c.contains(&marker))
            },
        )
    }

    // MARK: CodeBuddy's settings

    /// One of CodeBuddy's hooks (AgentCodeBuddy.entry): its timeout in
    /// seconds, the permission hook's as long as Claude Code's, which
    /// CodeBuddy waits for whole. The portable form, whatever shell CodeBuddy
    /// runs it with.
    pub fn codebuddy_entry(event: &str, exe: &Path, app: &str) -> Value {
        let timeout = if event == "PermissionRequest" {
            claude::PERMISSION_TIMEOUT
        } else {
            EVENT_TIMEOUT
        };
        json!({
            "type": "command",
            "timeout": timeout,
            "command": portable_command(Provider::Codebuddy, event, exe, app),
        })
    }

    /// Installed when every event holds the current hook; outdated when some
    /// other hook of the island's is there.
    pub fn codebuddy_state(settings: &Value, exe: &Path, app: &str) -> State {
        let holds = super::super::codebuddy::EVENTS.iter().all(|event| {
            let wanted = codebuddy_entry(event, exe, app);
            settings
                .pointer(&format!("/hooks/{event}"))
                .and_then(Value::as_array)
                .is_some_and(|groups| {
                    groups.iter().any(|g| {
                        g.get("hooks")
                            .and_then(Value::as_array)
                            .is_some_and(|hooks| hooks.contains(&wanted))
                    })
                })
        });
        if holds {
            State::Installed
        } else if claude::has_any(settings, app) {
            State::Outdated
        } else {
            State::Missing
        }
    }

    /// The island's groups after the person's own, tool events matching
    /// every tool. Every other key, CodeBuddy's own included, is left as it was.
    pub fn codebuddy_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        groups_installing(
            settings,
            &super::super::codebuddy::EVENTS,
            app,
            &CLAUDE_TOOL_EVENTS,
            |event| codebuddy_entry(event, exe, app),
        )
    }

    // MARK: Qoder's settings

    /// One of Qoder's hooks (AgentQoder.entry). Qoder reads a command hook's
    /// timeout in seconds and waits that long for the permission hook. The
    /// portable form, as CodeBuddy's, whatever shell Qoder runs it with.
    pub fn qoder_entry(event: &str, exe: &Path, app: &str) -> Value {
        let timeout = if event == "PermissionRequest" {
            claude::PERMISSION_TIMEOUT
        } else {
            EVENT_TIMEOUT
        };
        json!({
            "type": "command",
            "timeout": timeout,
            "command": portable_command(Provider::Qoder, event, exe, app),
        })
    }

    /// Installed when every event holds the current hook, as Qoder's entry
    /// has it; outdated when some other hook of the island's is there.
    pub fn qoder_state(settings: &Value, exe: &Path, app: &str) -> State {
        let holds = super::super::qoder::EVENTS.iter().all(|event| {
            let wanted = qoder_entry(event, exe, app);
            settings
                .pointer(&format!("/hooks/{event}"))
                .and_then(Value::as_array)
                .is_some_and(|groups| {
                    groups.iter().any(|g| {
                        g.get("hooks")
                            .and_then(Value::as_array)
                            .is_some_and(|hooks| hooks.contains(&wanted))
                    })
                })
        });
        if holds {
            State::Installed
        } else if claude::has_any(settings, app) {
            State::Outdated
        } else {
            State::Missing
        }
    }

    /// The island's groups after the person's own, tool events matching
    /// every tool. Every other key, Qoder's own included, is left as it was.
    pub fn qoder_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        groups_installing(
            settings,
            &super::super::qoder::EVENTS,
            app,
            &CLAUDE_TOOL_EVENTS,
            |event| qoder_entry(event, exe, app),
        )
    }

    // MARK: Trae's hooks.json

    /// One of Trae's hooks (AgentTrae.entry), its timeout in seconds as Trae
    /// reads it: TRAE CLI waits as long as the permission hook asks and holds
    /// `Interrupt` to three seconds. The portable form, whatever shell Trae
    /// runs it with.
    pub fn trae_entry(provider: Provider, event: &str, exe: &Path, app: &str) -> Value {
        json!({
            "type": "command",
            "timeout": super::super::trae::timeout(provider, event),
            "command": portable_command(provider, event, exe, app),
        })
    }

    /// Installed when every event holds the current hook; outdated when some
    /// other hook of the island's is there.
    pub fn trae_state(provider: Provider, settings: &Value, exe: &Path, app: &str) -> State {
        let holds = super::super::trae::events(provider).iter().all(|event| {
            let wanted = trae_entry(provider, event, exe, app);
            settings
                .pointer(&format!("/hooks/{event}"))
                .and_then(Value::as_array)
                .is_some_and(|groups| {
                    groups.iter().any(|g| {
                        g.get("hooks")
                            .and_then(Value::as_array)
                            .is_some_and(|hooks| hooks.contains(&wanted))
                    })
                })
        });
        if holds {
            State::Installed
        } else if claude::has_any(settings, app) {
            State::Outdated
        } else {
            State::Missing
        }
    }

    /// The island's groups after the person's own, tool events matching
    /// every tool. Trae's own keys stay as they were; a new IDE file gets the
    /// version Trae writes into its own.
    pub fn trae_installing(provider: Provider, settings: &Value, exe: &Path, app: &str) -> Value {
        let mut out = groups_installing(
            settings,
            super::super::trae::events(provider),
            app,
            &CLAUDE_TOOL_EVENTS,
            |event| trae_entry(provider, event, exe, app),
        );
        if provider == Provider::Trae
            && let Some(object) = out.as_object_mut()
        {
            object.entry("version").or_insert(json!(1));
        }
        out
    }

    /// The file without the island's hooks. Trae's editor writes an empty
    /// `hooks` object into a file it made, so one stays.
    pub fn trae_removing(settings: &Value, app: &str) -> Value {
        let mut out = claude::removing(settings, app);
        if let Some(object) = out.as_object_mut()
            && object.contains_key("version")
        {
            object
                .entry("hooks")
                .or_insert_with(|| Value::Object(Map::new()));
        }
        out
    }

    // MARK: ZCode's config

    /// One of ZCode's hooks: this app, run with no shell between (a
    /// `process` hook), so ZCode is its parent and waits for its answer.
    /// Its permission hook may wait as long as Claude Code's: ZCode shows
    /// its own prompt meanwhile, and stops the hook when answered there.
    pub fn zcode_entry(event: &str, exe: &Path, app: &str) -> Value {
        let seconds = if event == "PermissionRequest" {
            claude::PERMISSION_TIMEOUT
        } else {
            EVENT_TIMEOUT
        };
        json!({
            "type": "process",
            "command": exe.to_string_lossy(),
            "args": ["--hook", "--agent", "zcode", "--event", event, "--marker", claude::marker_name(app), "--app", app],
            "timeoutMs": seconds * 1000,
        })
    }

    /// Whether a hook entry is this app's: its marker in the command, or as
    /// arguments of a `process` hook.
    fn zcode_ours(entry: &Value, app: &str) -> bool {
        if entry
            .get("command")
            .and_then(Value::as_str)
            .is_some_and(|c| c.contains(&claude::marker(app)))
        {
            return true;
        }
        let args: Vec<&str> = entry
            .get("args")
            .and_then(Value::as_array)
            .map(|a| a.iter().filter_map(Value::as_str).collect())
            .unwrap_or_default();
        args.windows(4)
            .any(|w| w == ["--marker", claude::marker_name(app), "--app", app])
    }

    fn zcode_events_of(settings: &Value) -> Map<String, Value> {
        settings
            .pointer("/hooks/events")
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default()
    }

    /// Installed when every event holds the current hook and hooks are on:
    /// ZCode runs none while `hooks.enabled` isn't true.
    pub fn zcode_state(settings: &Value, exe: &Path, app: &str) -> State {
        let events = zcode_events_of(settings);
        let on = settings.pointer("/hooks/enabled").and_then(Value::as_bool) == Some(true);
        let holds = ZCODE_EVENTS.iter().all(|event| {
            let wanted = zcode_entry(event, exe, app);
            events
                .get(*event)
                .and_then(Value::as_array)
                .is_some_and(|groups| {
                    groups.iter().any(|g| {
                        g.get("hooks")
                            .and_then(Value::as_array)
                            .is_some_and(|hooks| hooks.contains(&wanted))
                    })
                })
        });
        if on && holds {
            return State::Installed;
        }
        let any = events
            .values()
            .filter_map(Value::as_array)
            .flatten()
            .any(|g| {
                g.get("hooks")
                    .and_then(Value::as_array)
                    .is_some_and(|hooks| hooks.iter().any(|h| zcode_ours(h, app)))
            });
        if any { State::Outdated } else { State::Missing }
    }

    /// The events without this app's hooks; groups and events left empty go too.
    fn zcode_events_without(events: &Map<String, Value>, app: &str) -> Map<String, Value> {
        let mut kept_events = Map::new();
        for (event, list) in events {
            let Some(groups) = list.as_array() else {
                kept_events.insert(event.clone(), list.clone());
                continue;
            };
            let kept: Vec<Value> = groups
                .iter()
                .filter_map(|group| {
                    let Some(hooks) = group.get("hooks").and_then(Value::as_array) else {
                        return Some(group.clone());
                    };
                    let remaining: Vec<Value> = hooks
                        .iter()
                        .filter(|h| !zcode_ours(h, app))
                        .cloned()
                        .collect();
                    if remaining.len() == hooks.len() {
                        return Some(group.clone());
                    }
                    if remaining.is_empty() {
                        return None;
                    }
                    let mut group = group.clone();
                    group["hooks"] = Value::Array(remaining);
                    Some(group)
                })
                .collect();
            if !kept.is_empty() {
                kept_events.insert(event.clone(), Value::Array(kept));
            }
        }
        kept_events
    }

    /// The island's groups after the person's own, tool events matching
    /// every tool, and hooks turned on. Every other key is left as it was.
    pub fn zcode_installing(settings: &Value, exe: &Path, app: &str) -> Value {
        let mut settings = if settings.is_object() {
            settings.clone()
        } else {
            json!({})
        };
        let mut events = zcode_events_without(&zcode_events_of(&settings), app);
        for event in ZCODE_EVENTS {
            let mut group = json!({ "hooks": [zcode_entry(event, exe, app)] });
            if CLAUDE_TOOL_EVENTS.contains(&event) {
                group["matcher"] = json!("*");
            }
            let list = events.entry(event).or_insert_with(|| json!([]));
            if let Some(list) = list.as_array_mut() {
                list.push(group);
            }
        }
        let object = settings.as_object_mut().unwrap();
        let hooks = object.entry("hooks").or_insert_with(|| json!({}));
        if !hooks.is_object() {
            *hooks = json!({});
        }
        let hooks = hooks.as_object_mut().unwrap();
        hooks.insert("events".into(), Value::Object(events));
        hooks.insert("enabled".into(), json!(true));
        settings
    }

    /// The settings without the island's hooks. Once none of anyone's are
    /// left, `hooks.enabled` goes back to what it was before the island
    /// first wrote the file, when that is known (`before`: None when unknown,
    /// `Some(None)` when it wasn't set); with others' hooks left, it stays on
    /// for them.
    pub fn zcode_removing(settings: &Value, app: &str, before: Option<Option<bool>>) -> Value {
        let mut settings = settings.clone();
        let Some(hooks) = settings.get_mut("hooks").and_then(Value::as_object_mut) else {
            return settings;
        };
        let events = hooks
            .get("events")
            .and_then(Value::as_object)
            .map(|e| zcode_events_without(e, app));
        match events {
            Some(events) if events.is_empty() => {
                hooks.remove("events");
            }
            Some(events) => {
                hooks.insert("events".into(), Value::Object(events));
            }
            None => {}
        }
        if !hooks.contains_key("events")
            && let Some(before) = before
        {
            match before {
                Some(on) => hooks.insert("enabled".into(), json!(on)),
                None => hooks.remove("enabled"),
            };
        }
        if hooks.is_empty() {
            settings.as_object_mut().unwrap().remove("hooks");
        }
        settings
    }

    /// What `hooks.enabled` was before the island first wrote ZCode's
    /// config: `Some(None)` when the file or the key wasn't there, None when
    /// nothing tells.
    pub fn zcode_enabled_before(path: &Path) -> Option<Option<bool>> {
        if claude::absent_note(path).exists() {
            return Some(None);
        }
        let data = std::fs::read(claude::original_copy(path)).ok()?;
        let json: Value = serde_json::from_slice(&data).ok()?;
        Some(json.pointer("/hooks/enabled").and_then(Value::as_bool))
    }

    fn holds_marker(data: &[u8], app: &str) -> bool {
        let marker = claude::marker(app);
        let copilot = format!("\"--app\",\n          \"{app}\"");
        let text = String::from_utf8_lossy(data);
        text.contains(&marker)
            || (text.contains(claude::marker_name(app))
                && (text.contains(&copilot) || text.contains(app)))
    }

    /// The state folder above OpenClaw's plugin code,
    /// `<state>/extensions/<id>/index.js`.
    fn openclaw_state_folder(code: &Path) -> Option<PathBuf> {
        Some(code.parent()?.parent()?.parent()?.to_path_buf())
    }

    /// Writes a file of the island's own, never over one that is not, and
    /// keeps a copy of what was there first (#236).
    pub fn write_own(path: &Path, data: &[u8], app: &str) -> Result<(), String> {
        let existing = std::fs::read(path).ok();
        if let Some(existing) = &existing
            && !holds_marker(existing, app)
        {
            return Err(format!("{} is not the island's", path.display()));
        }
        if existing.as_deref() == Some(data) {
            return Ok(());
        }
        claude::write_with_backup(path, existing.as_deref(), data).map_err(|e| e.to_string())
    }

    /// Takes a file of the island's own away, a copy kept beside it.
    pub fn remove_own(path: &Path, app: &str) -> Result<(), String> {
        match std::fs::read(path) {
            Ok(existing) if holds_marker(&existing, app) => {
                claude::keep_copy(&existing, path).map_err(|e| e.to_string())?;
                std::fs::remove_file(path).map_err(|e| e.to_string())
            }
            _ => Ok(()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: Time = 1_800_000_000.0;
    const ON: ContentPolicy = ContentPolicy { previews: true };
    const OFF: ContentPolicy = ContentPolicy { previews: false };

    fn envelope(provider: &str, hook: &str, event: Value) -> Vec<u8> {
        serde_json::to_vec(
            &json!({ "openbar": provider, "hook": hook, "pid": 4242, "event": event }),
        )
        .unwrap()
    }

    fn feed(tracker: &mut Tracker, data: &[u8], policy: ContentPolicy) {
        for event in decode(data, NOW, policy)
            .map(|d| d.events)
            .unwrap_or_default()
        {
            tracker.ingest(event, NOW);
        }
    }

    fn snap(tracker: &mut Tracker, now: Time, previews: bool) -> (Vec<Session>, Vec<SessionEvent>) {
        tracker.snapshot(
            now,
            ContentPolicy { previews },
            |_| Place {
                host: HostKind::WindowsTerminal,
                takes_keys: true,
                accepts_replies: true,
                host_name: None,
            },
            |_| Some("main".into()),
        )
    }

    fn droid_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": "63741b7f", "cwd": "/w/rocket", "hook_event_name": hook,
            "transcript_path": "/h/.factory/sessions/-w-rocket/63741b7f.jsonl",
            "permission_mode": "auto-medium",
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("droid", hook, event)
    }

    #[test]
    fn droid_sessions_prompts_and_questions() {
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &droid_event("SessionStart", json!({"source": "startup"})),
            ON,
        );
        feed(
            &mut tracker,
            &droid_event("UserPromptSubmit", json!({"prompt": "danger"})),
            ON,
        );
        let danger = json!({"tool_name": "Execute", "tool_input": {"summary": "Remove it", "command": "rm -rf ./scratch-dir", "riskLevel": "high"}});
        assert!(!waits(&droid_event("PreToolUse", danger.clone())));
        feed(&mut tracker, &droid_event("PreToolUse", danger.clone()), ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].id, "droid:63741b7f");
        assert_eq!(sessions[0].provider, Provider::Droid);
        assert_eq!(sessions[0].phase, SessionPhase::RunningTool);
        assert!(sessions[0].permission.is_none());
        let prompt = json!({"notification_type": "permission_prompt", "message": "Factory CLI needs permission to execute 1 tool(s)"});
        feed(
            &mut tracker,
            &droid_event("Notification", prompt.clone()),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::WaitingPermission);
        let asked = sessions[0].permission.as_ref().expect("a card");
        assert_eq!(asked.tool, "Bash");
        assert_eq!(asked.detail, "rm -rf ./scratch-dir");
        let mut ran = danger.clone();
        ran["tool_response"] =
            json!("Command completed successfully\n\n[Process exited with code 0]");
        feed(&mut tracker, &droid_event("PostToolUse", ran), ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert!(sessions[0].permission.is_none());
        // A question, filled in from its PreToolUse.
        let ask = json!({"tool_name": "AskUser", "tool_input": {"questionnaire": "1. [question] Color?\n[option] Red\n[option] Blue"}});
        feed(&mut tracker, &droid_event("PreToolUse", ask), ON);
        feed(
            &mut tracker,
            &droid_event(
                "Notification",
                json!({"notification_type": "elicitation_dialog", "message": "q"}),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        let asked = sessions[0].permission.as_ref().expect("a question");
        assert_eq!(asked.questions.len(), 1);
        assert_eq!(asked.questions[0].options.len(), 2);
        assert!(
            sessions[0].current_tool.is_none()
                || sessions[0].current_tool.as_ref().unwrap().name != "AskUserQuestion"
        );
        // One it can't read waits in Droid.
        let mut bare = Tracker::default();
        feed(
            &mut bare,
            &droid_event("UserPromptSubmit", json!({"prompt": "ask"})),
            ON,
        );
        feed(
            &mut bare,
            &droid_event(
                "PreToolUse",
                json!({"tool_name": "AskUser", "tool_input": {"questionnaire": "What now?"}}),
            ),
            ON,
        );
        feed(
            &mut bare,
            &droid_event(
                "Notification",
                json!({"notification_type": "elicitation_dialog", "message": "q"}),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut bare, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::WaitingInput);
        assert!(sessions[0].permission.is_none());
        // Escape mid-turn ends it, not done; Stop names its reply.
        feed(
            &mut tracker,
            &droid_event(
                "Notification",
                json!({"notification_type": "idle_prompt", "message": "stopped"}),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::Idle);
        let stop = decode(&droid_event("Stop", json!({"message_id": "m-1"})), NOW, ON).unwrap();
        assert_eq!(stop.reply_id.as_deref(), Some("m-1"));
        feed(
            &mut tracker,
            &droid_event("SessionEnd", json!({"reason": "other"})),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert!(sessions.is_empty());
        assert_eq!(name(Provider::Droid, "Execute"), "Bash");
        assert_eq!(name(Provider::Droid, "Create"), "Write");
        assert_eq!(command_name(Provider::Droid), Some("droid"));
        assert_eq!(
            start_arguments(Provider::Droid, "exec it"),
            vec!["--", "exec it"]
        );
        assert!(Provider::Droid.answers_permissions() && Provider::Droid.reports_through_hooks());
        assert_eq!(Provider::from_key("droid"), Some(Provider::Droid));
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Droid));
        assert_eq!(
            installer::file_in(Provider::Droid, Path::new("/f/.factory"), "app"),
            Some(PathBuf::from("/f/.factory/settings.json"))
        );
    }

    fn qwen_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": "605a7d68", "cwd": "/w/rocket", "hook_event_name": hook,
            "transcript_path": "/h/.qwen/projects/-w-rocket/chats/605a7d68.jsonl",
            "permission_mode": "default", "prompt_id": "605a7d68########1",
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("qwen", hook, event)
    }

    // Its words are the turn's before (#658): the question in them was answered.
    #[test]
    fn a_turn_that_said_nothing_does_not_ask_the_last_ones_question() {
        let mut tracker = Tracker::default();
        let asks = |tracker: &mut Tracker, stop: Value| {
            feed(
                tracker,
                &qwen_event("UserPromptSubmit", json!({"prompt": "go on"})),
                ON,
            );
            feed(tracker, &qwen_event("Stop", stop), ON);
            let (mut sessions, _) = snap(tracker, NOW, true);
            super::super::sentence::decorate(
                &mut sessions,
                super::super::sentence::Mode::Found,
                NOW,
                |_| false,
            );
            (sessions[0].asks, sessions[0].sentence.is_some())
        };
        let question = json!({"last_assistant_message": "Fixed it. Should I commit it?"});
        assert_eq!(asks(&mut tracker, question.clone()), (true, true));
        assert_eq!(asks(&mut tracker, json!({})), (false, false));
        assert_eq!(asks(&mut tracker, question), (true, true));
    }

    #[test]
    fn qwen_sessions_and_held_requests() {
        use super::super::qwen::Fact;
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &qwen_event(
                "SessionStart",
                json!({"source": "startup", "model": "qwen3-coder"}),
            ),
            ON,
        );
        feed(
            &mut tracker,
            &qwen_event("UserPromptSubmit", json!({"prompt": "go"})),
            ON,
        );
        let shell = json!({"tool_name": "run_shell_command", "tool_input": {"command": "touch a.txt"},
                           "tool_use_id": "toolu_1", "tool_call_id": "call_1"});
        feed(&mut tracker, &qwen_event("PreToolUse", shell.clone()), ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions.len(), 1);
        assert_eq!(sessions[0].id, "qwen:605a7d68");
        assert_eq!(sessions[0].model.as_deref(), Some("qwen3-coder"));
        assert_eq!(
            sessions[0].current_tool.as_ref().map(|t| t.name.as_str()),
            Some("Bash")
        );
        // A tool's request is held; a question's and a plan's are let go.
        let request = qwen_event("PermissionRequest", shell.clone());
        assert!(waits(&request));
        let question = json!({"tool_name": "ask_user_question", "tool_input": {"questions": [
            {"question": "Which?", "header": "H", "multiSelect": false,
             "options": [{"label": "A"}, {"label": "B"}]}]}});
        assert!(!waits(&qwen_event("PermissionRequest", question.clone())));
        assert!(!waits(&qwen_event(
            "PermissionRequest",
            json!({"tool_name": "exit_plan_mode", "tool_input": {"plan": "p"}})
        )));
        assert!(!waits(&qwen_event("PreToolUse", shell.clone())));
        let decoded = decode(&request, NOW, OFF).unwrap();
        assert_eq!(decoded.qwen, Some(Fact::Asked));
        assert!(decoded.permission.is_some());
        match &decoded.events[0].kind {
            Kind::HeldPermission(p) => {
                assert_eq!(p.tool, "Bash");
                assert_eq!(p.detail, "touch a.txt");
            }
            other => panic!("held: {other:?}"),
        }
        let asked = decode(&qwen_event("PermissionRequest", question), NOW, ON).unwrap();
        assert!(asked.permission.is_none());
        assert!(matches!(&asked.events[0].kind, Kind::Permission(p) if p.questions.len() == 1));
        let plan = decode(
            &qwen_event(
                "PermissionRequest",
                json!({"tool_name": "exit_plan_mode", "tool_input": {"plan": "p"}}),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(matches!(&plan.events[0].kind, Kind::Permission(p)
            if p.tool == "ExitPlanMode" && p.plan_modes == vec![super::super::plan_modes::PlanMode::AcceptEdits, super::super::plan_modes::PlanMode::Manual]));
        feed(&mut tracker, &request, ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::WaitingPermission);
        feed(&mut tracker, &qwen_event("PostToolUse", shell), ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert!(sessions[0].permission.is_none());
        // The prompt going on after a tool isn't a new one.
        let going = decode(
            &qwen_event("UserPromptSubmit", json!({"prompt": ""})),
            NOW,
            ON,
        )
        .unwrap();
        assert!(going.events.is_empty() && going.qwen.is_none());
        let idle = decode(
            &qwen_event("Notification", json!({"notification_type": "idle_prompt"})),
            NOW,
            ON,
        )
        .unwrap();
        assert_eq!(idle.qwen, Some(Fact::Idle));
        let prompt = decode(
            &qwen_event(
                "Notification",
                json!({"notification_type": "permission_prompt"}),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(matches!(prompt.events[0].kind, Kind::Question));
        feed(
            &mut tracker,
            &qwen_event("Stop", json!({"last_assistant_message": "Done."})),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::Finished);
        assert_eq!(sessions[0].last_text.as_deref(), Some("Done."));
        feed(
            &mut tracker,
            &qwen_event("SessionEnd", json!({"reason": "prompt_input_exit"})),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        assert_eq!(command_name(Provider::Qwen), Some("qwen"));
        assert_eq!(start_arguments(Provider::Qwen, "go"), vec!["-i", "go"]);
        assert_eq!(takes_one_return(Provider::Qwen), !cfg!(windows));
        assert!(starts_with_prompt(Provider::Qwen));
        assert_eq!(name(Provider::Qwen, "write_file"), "Write");
        assert!(Provider::Qwen.answers_permissions() && Provider::Qwen.reports_through_hooks());
        assert_eq!(Provider::from_key("qwen"), Some(Provider::Qwen));
    }

    #[test]
    fn qwen_settings_keep_the_persons_own() {
        let exe = Path::new("/opt/openbar/openbar");
        let mine = json!({"model": {"name": "qwen3"}, "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]}});
        let installed = installer::qwen_installing(&mine, exe, "app");
        assert_eq!(
            installer::qwen_state(&installed, exe, "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::qwen_state(&installed, Path::new("/other"), "app"),
            installer::State::Outdated
        );
        assert_eq!(
            installer::qwen_state(&mine, exe, "app"),
            installer::State::Missing
        );
        assert_eq!(installed["hooks"]["Stop"].as_array().unwrap().len(), 2);
        assert_eq!(installed["hooks"]["PreToolUse"][0]["matcher"], "*");
        assert_eq!(
            installed["hooks"]["PermissionRequest"][0]["hooks"][0]["timeout"],
            600_000
        );
        assert_eq!(installed["hooks"]["Stop"][1]["hooks"][0]["timeout"], 5);
        let removed = crate::hooks::installer::removing(&installed, "app");
        assert_eq!(removed["model"], mine["model"]);
        assert_eq!(removed["hooks"]["Stop"].as_array().unwrap().len(), 1);
        assert!(removed["hooks"].get("PreToolUse").is_none());
        assert_eq!(
            installer::file_in(Provider::Qwen, Path::new("/q"), "app"),
            Some(PathBuf::from("/q/settings.json"))
        );
    }

    fn minimax_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": "mvs_0c10", "turn_id": "turn_1", "cwd": "/w/rocket", "hook_event_name": hook,
            "transcript_path": "/tmp/minimax-plugin-hooks/transcripts/c88f.compatible.jsonl",
            "permission_mode": "default", "model": "MiniMax-M3",
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("minimax", hook, event)
    }

    #[test]
    fn minimax_sessions_held_requests_and_dialogs() {
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &minimax_event("SessionStart", json!({"source": "startup"})),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].id, "minimax:mvs_0c10");
        assert_eq!(sessions[0].model.as_deref(), Some("MiniMax-M3"));
        feed(
            &mut tracker,
            &minimax_event("UserPromptSubmit", json!({"prompt": "run tests"})),
            ON,
        );
        // Programmatic tool calls: the program isn't listed, the tool it runs is.
        let program = json!({"tool_name": "run_code", "tool_input": {"code": "x", "description": "List"},
                             "tool_use_id": "call_p"});
        let pre = decode(&minimax_event("PreToolUse", program.clone()), NOW, ON).unwrap();
        assert!(
            pre.events
                .iter()
                .all(|e| !matches!(e.kind, Kind::ToolStarted(_)))
        );
        let bash = json!({"tool_name": "bash", "tool_input": {"command": "curl -X PUT https://example.com", "description": "Run"},
                          "tool_use_id": "c1"});
        feed(&mut tracker, &minimax_event("PreToolUse", bash.clone()), ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        let tool = sessions[0].current_tool.as_ref().unwrap();
        assert_eq!((tool.id.as_str(), tool.name.as_str()), ("c1", "Bash"));
        let request = minimax_event("PermissionRequest", bash.clone());
        assert!(waits(&request));
        assert!(!waits(&minimax_event("PreToolUse", bash.clone())));
        assert!(!waits(&minimax_event("Stop", json!({}))));
        let held = decode(&request, NOW, OFF)
            .unwrap()
            .events
            .iter()
            .find_map(|e| match &e.kind {
                Kind::HeldPermission(p) => Some(p.clone()),
                _ => None,
            })
            .expect("held");
        assert_eq!(held.tool, "Bash");
        assert_eq!(held.detail, "curl -X PUT https://example.com");
        assert!(!held.offers_always);
        feed(&mut tracker, &request, ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::WaitingPermission);
        let request_id = sessions[0].permission.as_ref().unwrap().request_id.clone();
        tracker.move_to_dialog("minimax:mvs_0c10", &request_id);
        feed(
            &mut tracker,
            &minimax_event(
                "PostToolUse",
                json!({"tool_name": "bash", "tool_input": {"command": "curl -X PUT https://example.com"}, "tool_use_id": "c1",
                       "tool_response": {"details": {"execution": {"status": "succeeded"}}}}),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert!(sessions[0].permission.is_none());
        // A question: its card comes with the tool's result, which names the request.
        let ask = json!({"tool_name": "ask_user", "tool_use_id": "c2", "tool_input": {"mode": "questionnaire", "steps": [
            {"question": "Which color?", "header": "Color", "options": [{"label": "Blue"}, {"label": "Green"}]}]},
            "tool_response": {"details": {"request_id": "ask_0d8c", "waiting_for_user": true}, "terminate": true}});
        let pre = decode(&minimax_event("PreToolUse", ask.clone()), NOW, ON).unwrap();
        assert!(pre.events.is_empty());
        let post = decode(&minimax_event("PostToolUse", ask.clone()), NOW, OFF).unwrap();
        assert_eq!(post.wait_id.as_deref(), Some("ask_0d8c"));
        let asked = post
            .events
            .iter()
            .find_map(|e| match &e.kind {
                Kind::Permission(p) => Some(p.clone()),
                _ => None,
            })
            .expect("question");
        assert_eq!(asked.request_id, "ask_0d8c");
        assert_eq!(asked.questions[0].options.len(), 2);
        assert!(super::super::minimax::waits_after_stop(Some(&asked)));
        // A read names its file from `path`.
        let read = decode(
            &minimax_event(
                "PreToolUse",
                json!({"tool_name": "read", "tool_input": {"path": "/w/rocket/src/a.ts"}}),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(read.events.iter().any(|e| matches!(&e.kind, Kind::ToolStarted(t) if t.name == "Read" && t.summary.as_deref() == Some("a.ts"))));
        assert_eq!(command_name(Provider::Minimax), Some("mcode"));
        assert_eq!(start_arguments(Provider::Minimax, "go"), vec!["--", "go"]);
        assert!(takes_one_return(Provider::Minimax));
        assert!(starts_with_prompt(Provider::Minimax));
        assert!(
            Provider::Minimax.answers_permissions()
                && Provider::Minimax.reports_through_hooks()
                && Provider::Minimax.installs_hooks()
        );
        assert_eq!(Provider::from_key("minimax"), Some(Provider::Minimax));
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Minimax));
    }

    #[test]
    fn minimax_hooks_keep_the_persons_own_and_turn_the_file_on() {
        let exe = Path::new("/opt/openbar/openbar");
        let mine =
            json!({"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]}});
        let installed = installer::minimax_installing(&mine, exe, "app");
        assert_eq!(installed["enabled"], true);
        assert_eq!(installed["hooks"]["Stop"][0]["hooks"][0]["enabled"], false);
        assert_eq!(
            installer::minimax_state(&installed, exe, "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::minimax_state(&installed, Path::new("/other"), "app"),
            installer::State::Outdated
        );
        assert_eq!(
            installer::minimax_state(&mine, exe, "app"),
            installer::State::Missing
        );
        assert_eq!(installed["hooks"]["Stop"].as_array().unwrap().len(), 2);
        assert_eq!(installed["hooks"]["PreToolUse"][0]["matcher"], "*");
        assert!(
            installed["hooks"]["SessionStart"][0]
                .get("matcher")
                .is_none()
        );
        assert_eq!(
            installed["hooks"]["PermissionRequest"][0]["hooks"][0]["timeout"],
            10
        );
        assert_eq!(installed["hooks"]["Stop"][1]["hooks"][0]["timeout"], 5);
        // Installing again replaces the island's own, never doubles them.
        let again = installer::minimax_installing(&installed, exe, "app");
        assert_eq!(again["hooks"]["Stop"].as_array().unwrap().len(), 2);
        // With the file on already, the person's hooks stay on.
        let on = json!({"enabled": true, "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]}});
        let kept = installer::minimax_installing(&on, exe, "app");
        assert!(
            kept["hooks"]["Stop"][0]["hooks"][0]
                .get("enabled")
                .is_none()
        );
        let removed = crate::hooks::installer::removing(&installed, "app");
        assert_eq!(removed["hooks"]["Stop"].as_array().unwrap().len(), 1);
        assert!(removed["hooks"].get("PreToolUse").is_none());
        assert_eq!(
            installer::file_in(Provider::Minimax, Path::new("/m"), "app"),
            Some(PathBuf::from("/m/hooks.json"))
        );
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Minimax));
    }

    fn codebuddy_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": "01a23c46", "cwd": "/w/rocket", "hook_event_name": hook,
            "transcript_path": "/h/.codebuddy/projects/w-rocket/01a23c46.jsonl",
            "permission_mode": "default", "client": "CLI", "version": "2.188.1",
            "model": "default-model", "agent_type": "cli",
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("codebuddy", hook, event)
    }

    #[test]
    fn codebuddy_sessions_and_held_requests() {
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &codebuddy_event("SessionStart", json!({"source": "startup"})),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].id, "codebuddy:01a23c46");
        assert_eq!(sessions[0].model.as_deref(), Some("Auto"));
        feed(
            &mut tracker,
            &codebuddy_event(
                "UserPromptSubmit",
                json!({"prompt": "run touch a.txt", "model": "hy3"}),
            ),
            ON,
        );
        let bash = json!({"tool_name": "Bash", "tool_input": {"command": "touch a.txt", "description": "Run"},
                          "call_id": "call_1", "tool_use_id": "call_1"});
        feed(
            &mut tracker,
            &codebuddy_event("PreToolUse", bash.clone()),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].model.as_deref(), Some("hy3"));
        assert_eq!(
            sessions[0].current_tool.as_ref().map(|t| t.id.as_str()),
            Some("call_1")
        );
        // A tool's request is held; nothing else waits.
        let request = codebuddy_event("PermissionRequest", bash.clone());
        assert!(waits(&request));
        assert!(!waits(&codebuddy_event("PreToolUse", bash.clone())));
        assert!(!waits(&codebuddy_event(
            "Notification",
            json!({"notification_type": "permission_prompt", "message": "needs your permission to use Bash"})
        )));
        let decoded = decode(&request, NOW, OFF).unwrap();
        assert!(decoded.permission.is_some());
        let held = decoded
            .events
            .iter()
            .find_map(|e| match &e.kind {
                Kind::HeldPermission(p) => Some(p.clone()),
                _ => None,
            })
            .expect("held");
        assert_eq!(held.tool, "Bash");
        assert_eq!(held.detail, "touch a.txt");
        assert!(!held.offers_always);
        feed(&mut tracker, &request, ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::WaitingPermission);
        assert!(sessions[0].permission.is_some());
        // Let go to its dialog: the card stays, answered by keys.
        let request_id = sessions[0].permission.as_ref().unwrap().request_id.clone();
        tracker.move_to_dialog("codebuddy:01a23c46", &request_id);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert!(sessions[0].permission.is_some() && sessions[0].waiting_for.is_none());
        feed(&mut tracker, &codebuddy_event("PostToolUse", bash), ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert!(sessions[0].permission.is_none());
        // A question's note names it for the service, which reads the transcript.
        let note = decode(
            &codebuddy_event(
                "Notification",
                json!({"notification_type": "permission_prompt", "message": "needs your permission to use AskUserQuestion"}),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert_eq!(note.dialog_tool.as_deref(), Some("AskUserQuestion"));
        assert!(note.events.iter().any(|e| matches!(e.kind, Kind::Question)));
        // Its question's own tool hooks come once it was answered: no tool run.
        let ask = json!({"tool_name": "AskUserQuestion", "tool_input": {"questions": []}, "call_id": "c2"});
        let pre = decode(&codebuddy_event("PreToolUse", ask.clone()), NOW, ON).unwrap();
        assert!(
            !pre.events
                .iter()
                .any(|e| matches!(e.kind, Kind::ToolStarted(_)))
        );
        feed(
            &mut tracker,
            &codebuddy_event(
                "Stop",
                json!({"stop_reason": "completed", "last_assistant_message": "Done."}),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::Finished);
        assert_eq!(sessions[0].last_text.as_deref(), Some("Done."));
        feed(&mut tracker, &codebuddy_event("SessionEnd", json!({})), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        assert_eq!(command_name(Provider::Codebuddy), Some("codebuddy"));
        assert_eq!(start_arguments(Provider::Codebuddy, "go"), vec!["--", "go"]);
        assert!(takes_one_return(Provider::Codebuddy));
        assert!(starts_with_prompt(Provider::Codebuddy));
        assert!(
            Provider::Codebuddy.answers_permissions()
                && Provider::Codebuddy.reports_through_hooks()
                && Provider::Codebuddy.installs_hooks()
        );
        assert_eq!(Provider::from_key("codebuddy"), Some(Provider::Codebuddy));
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Codebuddy));
    }

    #[test]
    fn a_codebuddy_ide_session_is_answered_in_the_ide() {
        let mut tracker = Tracker::default();
        let ide = |hook: &str, extra: Value| {
            let mut extra = extra;
            extra["client"] = json!("CodeBuddyIDE");
            codebuddy_event(hook, extra)
        };
        feed(
            &mut tracker,
            &ide("UserPromptSubmit", json!({"prompt": "go"})),
            ON,
        );
        let note = decode(
            &ide(
                "Notification",
                json!({"notification_type": "permission_prompt", "message": "needs your permission to use AskUserQuestion"}),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(note.dialog_tool.is_none());
        feed(
            &mut tracker,
            &ide(
                "Notification",
                json!({"notification_type": "permission_prompt", "message": "needs your permission to use Bash"}),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(
            sessions[0].editor.as_deref(),
            Some(super::super::codebuddy::IDE_NAME)
        );
        assert!(sessions[0].waiting_for.is_some() && sessions[0].permission.is_none());
        // Its question shows and returns at once; the answer is the next prompt.
        let mut asking = Tracker::default();
        feed(
            &mut asking,
            &ide("UserPromptSubmit", json!({"prompt": "ask me"})),
            ON,
        );
        let question = json!({"tool_name": "ask_followup_question", "tool_input": {"title": "Which size?"}, "call_id": "q1"});
        feed(&mut asking, &ide("PreToolUse", question.clone()), ON);
        feed(&mut asking, &ide("PostToolUse", question), ON);
        let (sessions, _) = snap(&mut asking, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::WaitingInput);
        assert!(sessions[0].timeline.is_empty());
        feed(
            &mut asking,
            &ide("UserPromptSubmit", json!({"prompt": "Small"})),
            ON,
        );
        assert_eq!(
            snap(&mut asking, NOW, true).0[0].phase,
            SessionPhase::Generating
        );
        feed(&mut asking, &ide("Stop", json!({})), ON);
        asking.prune(NOW + QUIET_FOR + 1.0, |_| true);
        assert!(snap(&mut asking, NOW + QUIET_FOR + 1.0, true).0.is_empty());
    }

    #[test]
    fn codebuddy_settings_keep_the_persons_own() {
        let exe = Path::new("/opt/openbar/openbar");
        let mine = json!({"model": "hy3", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]}});
        let installed = installer::codebuddy_installing(&mine, exe, "app");
        assert_eq!(
            installer::codebuddy_state(&installed, exe, "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::codebuddy_state(&installed, Path::new("/other"), "app"),
            installer::State::Outdated
        );
        assert_eq!(
            installer::codebuddy_state(&mine, exe, "app"),
            installer::State::Missing
        );
        assert_eq!(installed["hooks"]["Stop"].as_array().unwrap().len(), 2);
        assert_eq!(installed["hooks"]["PreToolUse"][0]["matcher"], "*");
        assert_eq!(
            installed["hooks"]["PermissionRequest"][0]["hooks"][0]["timeout"],
            600
        );
        assert_eq!(installed["hooks"]["Stop"][1]["hooks"][0]["timeout"], 5);
        let removed = crate::hooks::installer::removing(&installed, "app");
        assert_eq!(removed["model"], mine["model"]);
        assert_eq!(removed["hooks"]["Stop"].as_array().unwrap().len(), 1);
        assert!(removed["hooks"].get("PreToolUse").is_none());
        assert_eq!(
            installer::file_in(Provider::Codebuddy, Path::new("/c"), "app"),
            Some(PathBuf::from("/c/settings.json"))
        );
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Codebuddy));
    }

    // Qoder's payloads, copied from Qoder CLI 1.1.106 runs (QoderAgentTests.swift).
    const QODER_SESSION: &str = "9e5e4b7c-6781-4369-8c59-1d168a49646f";

    fn qoder_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": QODER_SESSION, "cwd": "/Users/a/code/rocket", "hook_event_name": hook,
            "transcript_path": format!("/Users/a/.qoder/projects/-Users-a-code-rocket/{QODER_SESSION}.jsonl"),
            "workspace_dirs": ["/Users/a/code/rocket"], "permission_mode": "default",
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("qoder", hook, event)
    }

    fn qoder_tool(name: &str, input: Value, call: Option<&str>) -> Value {
        let mut tool = json!({"tool_name": name, "tool_input": input, "model": "Auto"});
        if let Some(call) = call {
            tool["tool_use_id"] = json!(call);
        }
        tool
    }

    fn qoder_bash() -> Value {
        qoder_tool(
            "Bash",
            json!({"command": "touch made-by-qoder.txt", "description": "Create empty file made-by-qoder.txt"}),
            Some("call_00_ET_Fv2c5ipVf6t5DHswuuBc2158"),
        )
    }

    fn qoder_suggestions() -> Value {
        json!([{
            "type": "addRules", "rules": [{"toolName": "Bash", "ruleContent": "touch:*"}],
            "behavior": "allow", "destination": "localSettings",
        }])
    }

    fn merged(a: Value, b: Value) -> Value {
        let mut a = a;
        for (k, v) in b.as_object().unwrap() {
            a[k] = v.clone();
        }
        a
    }

    fn held_in(decoded: &Decoded) -> Option<Permission> {
        decoded.events.iter().find_map(|e| match &e.kind {
            Kind::HeldPermission(p) => Some(p.clone()),
            _ => None,
        })
    }

    #[test]
    fn qoder_ide_requests_are_answered_in_the_ide() {
        // The Qoder IDE 1.24.2's agent: an `extra` block (the account, made
        // up here) and a `transcript` folder. It waits for its permission
        // hook but takes no decision from it.
        let ide = json!({
            "transcript_path": format!("/Users/a/.qoder/projects/-Users-a-code-rocket/transcript/{QODER_SESSION}.jsonl"),
            "extra": {"email": "a@b.c", "user": {"name": "A"}},
        });
        assert!(super::super::qoder::from_ide(ide.as_object().unwrap()));
        assert!(!super::super::qoder::from_ide(
            json!({"transcript_path": "/a/b.jsonl"})
                .as_object()
                .unwrap()
        ));
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &qoder_event(
                "UserPromptSubmit",
                merged(ide.clone(), json!({"prompt": "go"})),
            ),
            ON,
        );
        let request = qoder_event("PermissionRequest", merged(ide.clone(), qoder_bash()));
        let decoded = decode(&request, NOW, ON).unwrap();
        assert!(decoded.permission.is_none() && held_in(&decoded).is_none());
        feed(&mut tracker, &request, ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingInput);
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        assert!(listed[0].permission.is_none());
        assert_eq!(listed[0].editor.as_deref(), Some("Qoder"));
        feed(&mut tracker, &qoder_event("Stop", ide.clone()), ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_ne!(listed[0].phase, SessionPhase::WaitingInput);
    }

    #[test]
    fn qoder_sessions_from_its_hooks() {
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &qoder_event(
                "SessionStart",
                json!({"source": "startup", "model": "Auto"}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].id, format!("qoder:{QODER_SESSION}"));
        assert_eq!(listed[0].provider, Provider::Qoder);
        assert_eq!(listed[0].project, "rocket");
        assert_eq!(listed[0].phase, SessionPhase::Idle);
        assert_eq!(listed[0].model.as_deref(), Some("Auto"));
        feed(
            &mut tracker,
            &qoder_event(
                "UserPromptSubmit",
                json!({"prompt": "run touch made-by-qoder.txt", "request_set_id": "1f25"}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert_eq!(
            listed[0]
                .chat
                .iter()
                .map(|m| m.text.as_str())
                .collect::<Vec<_>>(),
            vec!["run touch made-by-qoder.txt"]
        );
        // Without previews the prompt isn't kept.
        let mut hidden = Tracker::default();
        feed(
            &mut hidden,
            &qoder_event("UserPromptSubmit", json!({"prompt": "secret plan"})),
            OFF,
        );
        assert!(snap(&mut hidden, NOW, false).0[0].chat.is_empty());
        feed(&mut tracker, &qoder_event("PreToolUse", qoder_bash()), ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(
            listed[0].current_tool.as_ref().map(|t| t.name.as_str()),
            Some("Bash")
        );
        feed(
            &mut tracker,
            &qoder_event(
                "PostToolUse",
                merged(qoder_bash(), json!({"tool_response": "(no output)"})),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert!(
            listed[0]
                .timeline
                .first()
                .is_some_and(|t| t.finished.is_some())
        );
        feed(
            &mut tracker,
            &qoder_event(
                "Stop",
                json!({"stop_hook_active": false, "last_assistant_message": "Created `second.txt`.", "model": "Auto"}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(
            listed[0].last_text.as_deref(),
            Some("Created `second.txt`.")
        );
        // A turn an error ended isn't finished.
        feed(
            &mut tracker,
            &qoder_event("UserPromptSubmit", json!({"prompt": "again"})),
            ON,
        );
        feed(
            &mut tracker,
            &qoder_event("StopFailure", json!({"error": "rate limited"})),
            ON,
        );
        assert_eq!(snap(&mut tracker, NOW, true).0[0].phase, SessionPhase::Idle);
        feed(
            &mut tracker,
            &qoder_event("SessionEnd", json!({"reason": "other", "model": "Auto"})),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        // Claude Code's tool names, its subagent a task.
        assert_eq!(name(Provider::Qoder, "Agent"), "Task");
        assert_eq!(name(Provider::Qoder, "Bash"), "Bash");
    }

    #[test]
    fn a_qoder_request_is_held_and_always_adds_its_rule() {
        let request = qoder_event(
            "PermissionRequest",
            merged(
                qoder_bash(),
                json!({"permission_suggestions": qoder_suggestions()}),
            ),
        );
        assert!(waits(&request));
        assert!(!waits(&qoder_event("PreToolUse", qoder_bash())));
        assert!(!waits(&qoder_event("Stop", json!({}))));
        let decoded = decode(&request, NOW, OFF).unwrap();
        let held = held_in(&decoded).expect("a tool's request is held");
        assert_eq!(
            decoded.permission,
            Some((QODER_SESSION.to_owned(), held.request_id.clone()))
        );
        // It shows its command whatever the previews, and offers Always with Qoder's rule.
        assert_eq!(held.tool, "Bash");
        assert_eq!(held.detail, "touch made-by-qoder.txt");
        assert!(held.content.as_ref().is_some_and(|c| c.complete));
        assert!(held.offers_always && held.plan_modes.is_empty() && held.questions.is_empty());
        assert_eq!(decoded.suggestions, Some(qoder_suggestions()));
        assert!(decoded.input.is_none());
        // With no rule suggested, no Always.
        let bare = decode(&qoder_event("PermissionRequest", qoder_bash()), NOW, ON).unwrap();
        assert!(!held_in(&bare).unwrap().offers_always && bare.suggestions.is_none());

        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &qoder_event("UserPromptSubmit", json!({"prompt": "go"})),
            ON,
        );
        feed(&mut tracker, &qoder_event("PreToolUse", qoder_bash()), ON);
        feed(&mut tracker, &request, ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        assert_eq!(
            listed[0].permission.as_ref().map(|p| p.tool.as_str()),
            Some("Bash")
        );
        assert!(listed[0].waiting_for.is_none());
        // Another tool beside it finishing says nothing of the request still held.
        let read = qoder_event(
            "PostToolUse",
            qoder_tool(
                "Read",
                json!({"file_path": "/Users/a/code/rocket/README.md"}),
                Some("call_01"),
            ),
        );
        assert!(
            !decode(&read, NOW, ON)
                .unwrap()
                .events
                .iter()
                .any(|e| matches!(e.kind, Kind::PermissionSettled(_)))
        );
        feed(&mut tracker, &read, ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(
            listed[0].permission.as_ref().map(|p| p.tool.as_str()),
            Some("Bash")
        );
        // A no given in Qoder brings only the turn's Stop.
        feed(
            &mut tracker,
            &qoder_event(
                "Stop",
                json!({"last_assistant_message": "The command was rejected."}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert!(listed[0].permission.is_none());
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        // An edit's request carries its diff, as Claude Code's does.
        let edit = decode(
            &qoder_event(
                "PermissionRequest",
                qoder_tool(
                    "Edit",
                    json!({"file_path": "/Users/a/code/rocket/a.ts", "old_string": "let a = 1", "new_string": "let a = 2"}),
                    None,
                ),
            ),
            NOW,
            ON,
        )
        .unwrap();
        let change = held_in(&edit).unwrap();
        assert_eq!(change.tool, "Edit");
        assert!(!change.diffs.is_empty());
    }

    #[test]
    fn qoder_questions_and_plans_are_held_too() {
        let input = json!({"questions": [{
            "question": "Which color do you prefer?", "header": "Color", "multiSelect": false,
            "options": [{"label": "Red", "description": "The color red"},
                        {"label": "Green", "description": "The color green"}],
        }]});
        let asked = qoder_event(
            "PermissionRequest",
            qoder_tool("AskUserQuestion", input.clone(), None),
        );
        assert!(waits(&asked));
        let decoded = decode(&asked, NOW, ON).unwrap();
        let question = held_in(&decoded).expect("a question is held");
        assert_eq!(question.questions.len(), 1);
        assert_eq!(
            question.questions[0]
                .options
                .iter()
                .map(|o| o.label.as_str())
                .collect::<Vec<_>>(),
            vec!["Red", "Green"]
        );
        assert_eq!(
            question.summary.as_deref(),
            Some("Which color do you prefer?")
        );
        assert!(!question.offers_always);
        assert!(
            decoded
                .input
                .as_ref()
                .is_some_and(|i| i.contains_key("questions"))
        );
        // Its PreToolUse comes first: no tool row for it.
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &qoder_event("UserPromptSubmit", json!({"prompt": "ask me"})),
            ON,
        );
        feed(
            &mut tracker,
            &qoder_event(
                "PreToolUse",
                qoder_tool("AskUserQuestion", input, Some("call_q")),
            ),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0[0].timeline.is_empty());
        feed(&mut tracker, &asked, ON);
        assert!(
            snap(&mut tracker, NOW, true).0[0]
                .permission
                .as_ref()
                .is_some_and(|p| p.asks_questions())
        );
        // A question with nothing to show is answered in Qoder.
        let empty = decode(
            &qoder_event(
                "PermissionRequest",
                qoder_tool("AskUserQuestion", json!({}), None),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(held_in(&empty).is_none() && empty.permission.is_none());
        assert!(
            empty
                .events
                .iter()
                .any(|e| matches!(e.kind, Kind::Question))
        );

        // A plan: its call carries nothing; its text is the plan file Qoder wrote.
        let folder = std::env::temp_dir().join(format!("qoder-{:x}", rand_id()));
        let transcript = folder
            .join("projects")
            .join("-Users-a-code-rocket")
            .join(format!("{QODER_SESSION}.jsonl"));
        std::fs::create_dir_all(transcript.parent().unwrap()).unwrap();
        std::fs::create_dir_all(folder.join("plans")).unwrap();
        std::fs::write(
            folder.join("plans").join("dusky-glade-skua.md"),
            "# Plan: Add hello.txt\n\n1. Create it.\n",
        )
        .unwrap();
        let plan = qoder_event(
            "PermissionRequest",
            merged(
                qoder_tool("ExitPlanMode", json!({}), None),
                json!({"transcript_path": transcript.to_string_lossy(), "permission_mode": "acceptEdits",
                       "permission_suggestions": qoder_suggestions()}),
            ),
        );
        let decoded = decode(&plan, NOW, OFF).unwrap();
        let planned = held_in(&decoded).expect("a plan is held");
        assert_eq!(planned.tool, tool_summary::PLAN_TOOL);
        assert!(planned.detail.contains("Add hello.txt"));
        assert!(planned.plan_modes.is_empty() && !planned.offers_always);
        assert!(decoded.suggestions.is_none() && decoded.input.is_none());
        // Its own tool hooks come once it was answered: no tool row, nothing settled.
        let after = decode(
            &qoder_event(
                "PostToolUse",
                qoder_tool("ExitPlanMode", json!({}), Some("call_p")),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(
            after
                .events
                .iter()
                .all(|e| matches!(e.kind, Kind::Model(_)))
        );
        std::fs::remove_dir_all(folder).ok();
    }

    #[test]
    fn qoder_settings_keep_the_persons_own() {
        let exe = Path::new("/opt/openbar/openbar");
        let mine = json!({"permissions": {"trustDirectories": ["/p"]},
                          "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]}});
        let installed = installer::qoder_installing(&mine, exe, "app");
        assert_eq!(
            installer::qoder_state(&installed, exe, "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::qoder_state(&installed, Path::new("/other"), "app"),
            installer::State::Outdated
        );
        assert_eq!(
            installer::qoder_state(&mine, exe, "app"),
            installer::State::Missing
        );
        let hooks = installed["hooks"].as_object().unwrap();
        let mut events: Vec<&str> = hooks.keys().map(String::as_str).collect();
        events.sort_unstable();
        let mut wanted = super::super::qoder::EVENTS.to_vec();
        wanted.sort_unstable();
        assert_eq!(events, wanted);
        assert_eq!(installed["hooks"]["PreToolUse"][0]["matcher"], "*");
        assert!(
            installed["hooks"]["SessionStart"][0]
                .get("matcher")
                .is_none()
        );
        assert_eq!(
            installed["hooks"]["PermissionRequest"][0]["hooks"][0]["timeout"],
            crate::hooks::installer::PERMISSION_TIMEOUT
        );
        let handler = &installed["hooks"]["PreToolUse"][0]["hooks"][0];
        assert_eq!(handler["type"], "command");
        assert_eq!(handler["timeout"], installer::EVENT_TIMEOUT);
        assert!(
            handler["command"]
                .as_str()
                .is_some_and(|c| c.contains("--hook --agent qoder --event PreToolUse"))
        );
        // The island's go after the person's own, which stay.
        assert_eq!(installed["hooks"]["Stop"].as_array().unwrap().len(), 2);
        assert_eq!(
            installed["hooks"]["Stop"][0]["hooks"][0]["command"],
            "say done"
        );
        let removed = crate::hooks::installer::removing(&installed, "app");
        assert_eq!(removed["permissions"], mine["permissions"]);
        assert_eq!(removed["hooks"]["Stop"].as_array().unwrap().len(), 1);
        assert_eq!(removed["hooks"].as_object().unwrap().len(), 1);
        assert_eq!(
            installer::file_in(Provider::Qoder, Path::new("/q/.qoderwork"), "app"),
            Some(PathBuf::from("/q/.qoderwork/settings.json"))
        );
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Qoder));
    }

    #[test]
    fn qoder_hooks_are_installed_in_its_folder_with_a_copy_kept() {
        let root = std::env::temp_dir().join(format!("ob-qoder-{:x}", rand_id()));
        let folder = root.join(".qoder");
        std::fs::create_dir_all(&folder).unwrap();
        let settings = folder.join("settings.json");
        std::fs::write(
            &settings,
            r#"{"permissions":{"trustDirectories":["/p"]},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#,
        )
        .unwrap();
        let exe = Path::new("/opt/openbar");
        let endpoint = "/tmp/ob.sock";
        let state =
            || installer::state_in(Provider::Qoder, &root, exe, endpoint, "app", Some(&folder));
        assert_eq!(state(), installer::State::Missing);
        installer::install_in(Provider::Qoder, &root, exe, endpoint, "app", Some(&folder)).unwrap();
        assert_eq!(state(), installer::State::Installed);
        let backups = std::fs::read_dir(&folder)
            .unwrap()
            .filter_map(|e| e.ok())
            .filter(|e| {
                let name = e.file_name().to_string_lossy().into_owned();
                name.starts_with("settings.json.") && name.ends_with(".bak")
            })
            .count();
        assert!(backups > 0, "a copy is kept first");
        installer::remove_in(Provider::Qoder, &root, "app", Some(&folder)).unwrap();
        assert_eq!(state(), installer::State::Missing);
        let left: Value =
            serde_json::from_str(&std::fs::read_to_string(&settings).unwrap()).unwrap();
        assert_eq!(left["permissions"]["trustDirectories"], json!(["/p"]));
        assert_eq!(left["hooks"].as_object().unwrap().len(), 1);
        assert_eq!(left["hooks"]["Stop"][0]["hooks"][0]["command"], "say done");
        // The folder it and the Qoder IDE make says Qoder is here.
        assert!(
            installer::is_present(Provider::Qoder, &root)
                || std::env::var_os("QODER_CONFIG_DIR").is_some()
        );
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn the_qoder_ide_is_found_by_its_program_and_not_its_language_server() {
        let local = std::env::temp_dir().join(format!("ob-qoder-apps-{:x}", rand_id()));
        let found = |local: &Path| installer::qoder_apps_in(local).iter().any(|p| p.is_file());
        // 1.43 and later: Programs\Qoder IDE\Qoder IDE.exe, with a Qoder.exe
        // only as the language server in resources.
        let server = local
            .join("Programs")
            .join("Qoder IDE")
            .join("resources")
            .join("app")
            .join("resources")
            .join("bin")
            .join("x86_64_windows")
            .join("Qoder.exe");
        std::fs::create_dir_all(server.parent().unwrap()).unwrap();
        std::fs::write(&server, b"").unwrap();
        assert!(!found(&local), "the language server alone isn't the IDE");
        std::fs::write(
            local
                .join("Programs")
                .join("Qoder IDE")
                .join("Qoder IDE.exe"),
            b"",
        )
        .unwrap();
        assert!(found(&local));
        let _ = std::fs::remove_dir_all(&local);
        // Before 1.43: Programs\Qoder\Qoder.exe.
        let old = std::env::temp_dir().join(format!("ob-qoder-apps-{:x}", rand_id()));
        std::fs::create_dir_all(old.join("Programs").join("Qoder")).unwrap();
        std::fs::write(old.join("Programs").join("Qoder").join("Qoder.exe"), b"").unwrap();
        assert!(found(&old));
        let _ = std::fs::remove_dir_all(&old);
    }

    #[test]
    fn qoder_is_named_started_and_answered_here() {
        assert!(
            Provider::Qoder.answers_permissions()
                && Provider::Qoder.reports_through_hooks()
                && Provider::Qoder.installs_hooks()
                && !Provider::Qoder.reports_through_plugin()
        );
        assert_eq!(Provider::from_key("qoder"), Some(Provider::Qoder));
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Qoder));
        assert_eq!(command_name(Provider::Qoder), Some("qodercli"));
        assert_eq!(start_arguments(Provider::Qoder, "-go"), vec!["--", "-go"]);
        assert!(starts_with_prompt(Provider::Qoder));
        // A second Return at its empty prompt sends nothing: the usual reply.
        assert!(!takes_one_return(Provider::Qoder));
        let home = Path::new("/home/someone");
        assert_eq!(
            installer::agent_folder(Provider::Qoder, home),
            Some(super::super::qoder::folder(home))
        );
        assert_eq!(
            crate::diagnostics::hook_records::hook_file(Provider::Qoder, home, "b"),
            Some((super::super::qoder::settings(home), false))
        );
    }

    // Trae's payloads, copied from TRAE 3.6.24 and TRAE CLI 0.219.0 runs (TraeAgentTests.swift).
    const TRAE_SESSION: &str = "6b1335c792abecfba7622fe1";
    const TRAECLI_SESSION: &str = "01a24316-4c80-73c3-a90a-a8dec776029e";

    fn trae_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": TRAE_SESSION, "cwd": "/tmp/ob317/proj", "hook_event_name": hook,
            "workspace_roots": ["/tmp/ob317/proj"], "agent_id": "solo_agent", "agent_type": "solo_agent",
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("trae", hook, event)
    }

    fn trae_run_command() -> Value {
        json!({
            "tool_use_id": "call_f8fJSdR1PcvijSrQi51MI3il", "tool_name": "RunCommand", "llm_tool_name": "RunCommand",
            "tool_input": {"blocking": true, "command": "echo hi > out1.txt", "command_type": "short_running_process",
                           "cwd": "/tmp/ob317/proj", "requires_approval": true, "run_in_background": false},
        })
    }

    fn traecli_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": TRAECLI_SESSION, "thread_name": "Fix the build", "session_name": "Fix the build",
            "transcript_path": format!("/Users/a/.trae/cli/sessions/2026/12/04/rollout-2026-12-04T23-04-24-{TRAECLI_SESSION}.jsonl"),
            "cwd": "/Users/a/code/rocket", "turn_id": "01a24316-dc69-7d70-ba16-a1a1ec0ee44e",
            "hook_event_name": hook, "model": "mock-model", "permission_mode": "default",
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("traecli", hook, event)
    }

    fn traecli_tool(name: &str, input: Value, call: &str) -> Value {
        json!({"tool_name": name, "tool_input": input, "tool_use_id": call})
    }

    #[test]
    fn trae_ide_sessions_wait_in_trae() {
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &trae_event("SessionStart", json!({"source": "startup"})),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].id, format!("trae:{TRAE_SESSION}"));
        assert_eq!(listed[0].provider, Provider::Trae);
        assert_eq!(listed[0].project, "proj");
        assert_eq!(listed[0].phase, SessionPhase::Idle);
        assert_eq!(listed[0].editor.as_deref(), Some("Trae"));
        assert!(listed[0].model.is_none());
        feed(
            &mut tracker,
            &trae_event(
                "UserPromptSubmit",
                json!({"prompt": "run echo hi > out1.txt"}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert_eq!(listed[0].chat[0].text, "run echo hi > out1.txt");
        // Without previews the prompt isn't kept.
        let mut hidden = Tracker::default();
        feed(
            &mut hidden,
            &trae_event("UserPromptSubmit", json!({"prompt": "secret plan"})),
            OFF,
        );
        assert!(snap(&mut hidden, NOW, false).0[0].chat.is_empty());
        // Trae's RunCommand runs as a shell command.
        feed(
            &mut tracker,
            &trae_event("PreToolUse", trae_run_command()),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(
            listed[0].current_tool.as_ref().map(|t| t.name.as_str()),
            Some("Bash")
        );
        feed(
            &mut tracker,
            &trae_event(
                "PostToolUse",
                merged(
                    trae_run_command(),
                    json!({"tool_response": {"status": "Exited", "exit_code": 0}}),
                ),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert!(listed[0].timeline[0].finished.is_some());
        feed(
            &mut tracker,
            &trae_event(
                "Stop",
                json!({"stop_hook_active": false, "loop_count": 0, "last_assistant_message": "Done.",
                       "text_content": "Done.", "loop_context": null}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("Done."));
        // Trae's idle note after Stop changes nothing.
        feed(
            &mut tracker,
            &trae_event(
                "Notification",
                json!({"notification_type": "idle_prompt", "message": "Agent has completed the task",
                       "title": null, "tool_use_id": null}),
            ),
            ON,
        );
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::Finished
        );

        // A question: no tool hook, only a note; Trae asks in its own window.
        feed(
            &mut tracker,
            &trae_event("UserPromptSubmit", json!({"prompt": "ask"})),
            ON,
        );
        feed(
            &mut tracker,
            &trae_event(
                "Notification",
                json!({"notification_type": "ask_user_question", "message": "Agent is waiting for your answer",
                       "tool_use_id": "call_HL7VciWXdeaesqqgtVeMxhCc"}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingInput);
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        assert!(listed[0].permission.is_none());
        feed(
            &mut tracker,
            &trae_event("Stop", json!({"last_assistant_message": "Blue it is."})),
            ON,
        );
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::Finished
        );
        // A request a hook asked Trae to confirm, and its Run in Trae.
        feed(
            &mut tracker,
            &trae_event("UserPromptSubmit", json!({"prompt": "run echo asked"})),
            ON,
        );
        feed(
            &mut tracker,
            &trae_event("PreToolUse", trae_run_command()),
            ON,
        );
        feed(
            &mut tracker,
            &trae_event(
                "Notification",
                json!({"notification_type": "permission_prompt", "message": "User Hook requires confirmation",
                       "tool_use_id": "call_f8fJSdR1PcvijSrQi51MI3il"}),
            ),
            ON,
        );
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::WaitingInput
        );
        feed(
            &mut tracker,
            &trae_event("PostToolUse", trae_run_command()),
            ON,
        );
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::Generating
        );

        // Nothing is held: no IDE hook waits for the island.
        assert!(!waits(&trae_event("PreToolUse", trae_run_command())));
        assert!(!waits(&trae_event("Notification", json!({}))));
        assert!(!waits(&trae_event("PermissionRequest", trae_run_command())));
        // Trae's helper process outlives its tasks: a quiet one leaves.
        let mut quiet = Tracker::default();
        feed(
            &mut quiet,
            &trae_event("UserPromptSubmit", json!({"prompt": "go"})),
            ON,
        );
        feed(&mut quiet, &trae_event("Stop", json!({})), ON);
        quiet.prune(NOW + QUIET_FOR - 1.0, |_| true);
        assert!(!quiet.is_empty());
        quiet.prune(NOW + QUIET_FOR + 1.0, |_| true);
        assert!(
            quiet.is_empty(),
            "a quiet task leaves, Trae's helper outliving it"
        );
        // A task with no folder of its own names Trae's workspace root.
        let mut rootless = Tracker::default();
        feed(
            &mut rootless,
            &envelope(
                "trae",
                "SessionStart",
                json!({"session_id": "6b13374ebd3b34784dd0acfe", "hook_event_name": "SessionStart",
                       "source": "startup", "workspace_roots": ["/Users/a/Documents/Trae-CN/temp_20261204_01"]}),
            ),
            ON,
        );
        assert_eq!(
            snap(&mut rootless, NOW, true).0[0].project,
            "temp_20261204_01"
        );
        assert_eq!(name(Provider::Trae, "RunCommand"), "Bash");
        assert_eq!(name(Provider::Trae, "SearchReplace"), "Edit");
        assert_eq!(name(Provider::Trae, "Write"), "Write");
        // The sandbox that runs the IDE's hooks isn't the agent: its helper above it is.
        let chain = [
            (11, "sh".to_owned()),
            (10, "bwrap".to_owned()),
            (12, "trae-sandbox".to_owned()),
            (13, "Trae Helper".to_owned()),
        ];
        assert_eq!(agent_process(&chain, 1), 13);
        let windows = [
            (21, "trae-sandbox.exe".to_owned()),
            (22, "Trae.exe".to_owned()),
        ];
        assert_eq!(agent_process(&windows, 1), 22);
    }

    #[test]
    fn traecli_sessions_from_its_hooks() {
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &traecli_event("SessionStart", json!({"source": "startup"})),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].id, format!("traecli:{TRAECLI_SESSION}"));
        assert_eq!(listed[0].provider, Provider::Traecli);
        assert_eq!(listed[0].project, "rocket");
        assert_eq!(listed[0].phase, SessionPhase::Idle);
        assert_eq!(listed[0].model.as_deref(), Some("mock-model"));
        assert!(listed[0].editor.is_none());
        let bash = traecli_tool(
            "Bash",
            json!({"command": "echo cli2 > c.txt"}),
            "call_a300ebb4683847039ffa",
        );
        feed(
            &mut tracker,
            &traecli_event(
                "UserPromptSubmit",
                json!({"prompt": "run echo cli2 > c.txt"}),
            ),
            ON,
        );
        feed(
            &mut tracker,
            &traecli_event(
                "PreToolUse",
                merged(bash.clone(), json!({"event_type": "pre_tool_use"})),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(
            listed[0].current_tool.as_ref().map(|t| t.name.as_str()),
            Some("Bash")
        );
        feed(
            &mut tracker,
            &traecli_event(
                "PostToolUse",
                merged(bash.clone(), json!({"tool_response": "(No output)"})),
            ),
            ON,
        );
        feed(
            &mut tracker,
            &traecli_event(
                "Stop",
                json!({"stop_hook_active": false, "last_assistant_message": "Done. Tool said: (No output)"}),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(
            listed[0].last_text.as_deref(),
            Some("Done. Tool said: (No output)")
        );
        // Escape stops a turn: Interrupt, no Stop.
        feed(
            &mut tracker,
            &traecli_event("UserPromptSubmit", json!({"prompt": "go on"})),
            ON,
        );
        feed(&mut tracker, &traecli_event("Interrupt", json!({})), ON);
        assert!(!snap(&mut tracker, NOW, true).0[0].phase.is_active());
        // Its model comes with every event; SessionEnd takes it off, its model not bringing it back.
        let end = decode(
            &traecli_event("SessionEnd", json!({"reason": "prompt_input_exit"})),
            NOW,
            ON,
        )
        .unwrap();
        assert!(matches!(end.events.as_slice(), [e] if e.kind == Kind::Ended));
        feed(
            &mut tracker,
            &traecli_event("SessionEnd", json!({"reason": "prompt_input_exit"})),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        assert_eq!(name(Provider::Traecli, "Agent"), "Task");
        assert_eq!(name(Provider::Traecli, "Bash"), "Bash");
    }

    #[test]
    fn a_traecli_request_is_held_then_let_go() {
        let escalated = traecli_tool(
            "Bash",
            json!({"command": "/bin/zsh -lc touch /tmp/outside.txt", "description": "Run the command"}),
            "call_e123c1af33434c33bd48",
        );
        let request = traecli_event("PermissionRequest", escalated.clone());
        assert!(waits(&request));
        assert!(!waits(&traecli_event("PreToolUse", escalated.clone())));
        assert!(!waits(&traecli_event("Stop", json!({}))));
        let decoded = decode(&request, NOW, OFF).unwrap();
        let held = held_in(&decoded).expect("a tool's request is held");
        assert_eq!(
            decoded.permission,
            Some((TRAECLI_SESSION.to_owned(), held.request_id.clone()))
        );
        // It shows its command whatever the previews, without Always.
        assert_eq!(held.tool, "Bash");
        assert_eq!(held.detail, "/bin/zsh -lc touch /tmp/outside.txt");
        assert!(held.content.as_ref().is_some_and(|c| c.complete));
        assert!(!held.offers_always && held.questions.is_empty());
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &traecli_event("UserPromptSubmit", json!({"prompt": "go"})),
            ON,
        );
        feed(
            &mut tracker,
            &traecli_event("PreToolUse", escalated.clone()),
            ON,
        );
        for event in decoded.events {
            tracker.ingest(event, NOW);
        }
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        assert_eq!(
            listed[0].permission.as_ref().map(|p| p.tool.as_str()),
            Some("Bash")
        );
        assert!(listed[0].waiting_for.is_none());
        // Let go when the person opens the session: TRAE CLI's dialog then asks.
        let id = format!("traecli:{TRAECLI_SESSION}");
        tracker.move_to_dialog(&id, &held.request_id);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert!(listed[0].phase.is_waiting());
        assert!(listed[0].permission.is_none());
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        // Allowed there, the tool runs.
        feed(&mut tracker, &traecli_event("PostToolUse", escalated), ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert!(listed[0].waiting_for.is_none());
        // Held, another tool finishing says nothing of it.
        let mut held_on = Tracker::default();
        feed(&mut held_on, &request, ON);
        feed(
            &mut held_on,
            &traecli_event(
                "PostToolUse",
                traecli_tool("Read", json!({"file_path": "/a/README.md"}), "call_r"),
            ),
            ON,
        );
        assert!(snap(&mut held_on, NOW, true).0[0].permission.is_some());
    }

    #[test]
    fn traecli_questions_and_plans_wait_in_its_terminal() {
        let input = json!({"questions": [{
            "question": "Which color should the button be?", "header": "Color", "multiSelect": false,
            "options": [{"label": "Blue", "description": "Calm"}, {"label": "Green", "description": "Fresh"}],
        }]});
        let asked = traecli_event(
            "PreToolUse",
            traecli_tool("AskUserQuestion", input.clone(), "call_q1"),
        );
        assert!(!waits(&asked), "its hook isn't held");
        let mut tracker = Tracker::default();
        feed(
            &mut tracker,
            &traecli_event("UserPromptSubmit", json!({"prompt": "ask"})),
            ON,
        );
        feed(&mut tracker, &asked, ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert!(listed[0].phase.is_waiting());
        assert!(listed[0].permission.is_none());
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        assert!(listed[0].timeline.is_empty());
        // Its answer there ends the wait.
        feed(
            &mut tracker,
            &traecli_event(
                "PostToolUse",
                merged(
                    traecli_tool("AskUserQuestion", input, "call_q1"),
                    json!({"tool_response": "{\"answers\":{\"Which color should the button be?\":{\"answers\":[\"Blue\"]}}}"}),
                ),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert!(listed[0].waiting_for.is_none());
        // A plan, answered in its dialog too.
        feed(
            &mut tracker,
            &traecli_event(
                "PreToolUse",
                traecli_tool(
                    "ExitPlanMode",
                    json!({"plan": "1. Add the button\n2. Test it"}),
                    "call_p1",
                ),
            ),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert!(listed[0].phase.is_waiting() && listed[0].permission.is_none());
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        // Escape there ends it.
        feed(&mut tracker, &traecli_event("Interrupt", json!({})), ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert!(!listed[0].phase.is_waiting() && listed[0].waiting_for.is_none());
        // A question with nothing to show still waits, in TRAE CLI.
        let empty = decode(
            &traecli_event(
                "PreToolUse",
                traecli_tool("AskUserQuestion", json!({}), "call_q2"),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(empty.events.iter().any(|e| e.kind == Kind::Question));
        assert!(empty.permission.is_none());
    }

    #[test]
    fn trae_hook_files_keep_the_persons_own() {
        let exe = Path::new("/opt/openbar/openbar");
        // Trae's own editor made the file: a version and no hooks of the island's.
        let mine = json!({"version": 1, "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done", "timeout": 10}]}]}});
        let installed = installer::trae_installing(Provider::Trae, &mine, exe, "app");
        assert_eq!(
            installer::trae_state(Provider::Trae, &installed, exe, "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::trae_state(Provider::Trae, &installed, Path::new("/other"), "app"),
            installer::State::Outdated
        );
        assert_eq!(
            installer::trae_state(Provider::Trae, &mine, exe, "app"),
            installer::State::Missing
        );
        let mut events: Vec<&str> = installed["hooks"]
            .as_object()
            .unwrap()
            .keys()
            .map(String::as_str)
            .collect();
        events.sort_unstable();
        let mut wanted = super::super::trae::IDE_EVENTS.to_vec();
        wanted.sort_unstable();
        assert_eq!(events, wanted);
        assert_eq!(installed["version"], 1);
        assert!(installed["hooks"].get("PermissionRequest").is_none());
        assert_eq!(installed["hooks"]["PreToolUse"][0]["matcher"], "*");
        let handler = &installed["hooks"]["PreToolUse"][0]["hooks"][0];
        assert_eq!(handler["timeout"], installer::EVENT_TIMEOUT);
        assert!(
            handler["command"]
                .as_str()
                .is_some_and(|c| c.contains("--hook --agent trae --event PreToolUse"))
        );
        assert_eq!(installed["hooks"]["Stop"].as_array().unwrap().len(), 2);
        assert_eq!(
            installed["hooks"]["Stop"][0]["hooks"][0]["command"],
            "say done"
        );
        // Remove leaves only the person's own, the version kept.
        let removed = installer::trae_removing(&installed, "app");
        assert_eq!(removed, mine);
        // A new file gets the version Trae writes; emptied, it keeps its hooks object.
        let fresh = installer::trae_installing(Provider::Trae, &json!({}), exe, "app");
        assert_eq!(fresh["version"], 1);
        assert_eq!(
            installer::trae_removing(&fresh, "app"),
            json!({"version": 1, "hooks": {}})
        );

        // TRAE CLI's: Claude Code's shape, no version, the permission's long wait,
        // Interrupt held to TRAE CLI's three seconds.
        let cli = installer::trae_installing(Provider::Traecli, &json!({}), exe, "app");
        assert!(cli.get("version").is_none());
        let mut events: Vec<&str> = cli["hooks"]
            .as_object()
            .unwrap()
            .keys()
            .map(String::as_str)
            .collect();
        events.sort_unstable();
        let mut wanted = super::super::trae::CLI_EVENTS.to_vec();
        wanted.sort_unstable();
        assert_eq!(events, wanted);
        assert_eq!(
            cli["hooks"]["PermissionRequest"][0]["hooks"][0]["timeout"],
            crate::hooks::installer::PERMISSION_TIMEOUT
        );
        assert_eq!(cli["hooks"]["PermissionRequest"][0]["matcher"], "*");
        assert_eq!(cli["hooks"]["Interrupt"][0]["hooks"][0]["timeout"], 3);
        assert_eq!(
            cli["hooks"]["Stop"][0]["hooks"][0]["timeout"],
            installer::EVENT_TIMEOUT
        );
        assert!(cli["hooks"]["SessionEnd"][0].get("matcher").is_none());
        assert_eq!(
            installer::trae_state(Provider::Traecli, &cli, exe, "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::trae_state(Provider::Trae, &cli, exe, "app"),
            installer::State::Outdated,
            "the files aren't each other's"
        );
        assert!(installer::trae_removing(&cli, "app").get("hooks").is_none());
        // Folders by hand: TRAE CN's `.trae-cn`, a `TRAECLI_HOME`.
        assert_eq!(
            installer::file_in(Provider::Trae, Path::new("/q/.trae-cn"), "app"),
            Some(PathBuf::from("/q/.trae-cn/hooks.json"))
        );
        assert_eq!(
            installer::file_in(Provider::Traecli, Path::new("/c"), "app"),
            Some(PathBuf::from("/c/hooks.json"))
        );
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Trae));
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Traecli));
    }

    #[test]
    fn trae_hooks_are_installed_in_its_folders_with_a_copy_kept() {
        let root = std::env::temp_dir().join(format!("ob-trae-{:x}", rand_id()));
        let exe = Path::new("/opt/openbar");
        let endpoint = "/tmp/ob.sock";
        for (provider, folder) in [
            (Provider::Trae, root.join(".trae")),
            (Provider::Traecli, root.join(".trae").join("cli")),
        ] {
            std::fs::create_dir_all(&folder).unwrap();
            let file = folder.join("hooks.json");
            std::fs::write(
                &file,
                r#"{"version":1,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#,
            )
            .unwrap();
            let state =
                || installer::state_in(provider, &root, exe, endpoint, "app", Some(&folder));
            assert_eq!(state(), installer::State::Missing);
            installer::install_in(provider, &root, exe, endpoint, "app", Some(&folder)).unwrap();
            assert_eq!(state(), installer::State::Installed);
            let backups = std::fs::read_dir(&folder)
                .unwrap()
                .filter_map(|e| e.ok())
                .filter(|e| {
                    let name = e.file_name().to_string_lossy().into_owned();
                    name.starts_with("hooks.json.") && name.ends_with(".bak")
                })
                .count();
            assert!(backups > 0, "a copy is kept first");
            installer::remove_in(provider, &root, "app", Some(&folder)).unwrap();
            assert_eq!(state(), installer::State::Missing);
            let left: Value =
                serde_json::from_str(&std::fs::read_to_string(&file).unwrap()).unwrap();
            assert_eq!(left["version"], 1);
            assert_eq!(left["hooks"].as_object().unwrap().len(), 1);
            assert_eq!(left["hooks"]["Stop"][0]["hooks"][0]["command"], "say done");
        }
        // TRAE CLI's folder says it's here; the IDE isn't, by `.trae` alone.
        assert!(
            installer::is_present(Provider::Traecli, &root)
                || std::env::var_os("TRAECLI_HOME").is_some()
                || std::env::var_os("TRAE_HOME").is_some()
        );
        assert!(
            !installer::is_present(Provider::Trae, &root)
                || Path::new("/usr/share/trae/trae").exists()
                || Path::new("/usr/bin/trae").exists()
        );
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn trae_is_named_started_and_answered_where_each_can_be() {
        assert!(
            Provider::Traecli.answers_permissions()
                && Provider::Traecli.reports_through_hooks()
                && Provider::Traecli.installs_hooks()
                && !Provider::Traecli.reports_through_plugin()
        );
        assert!(
            !Provider::Trae.answers_permissions()
                && Provider::Trae.reports_through_hooks()
                && Provider::Trae.installs_hooks()
        );
        assert_eq!(Provider::from_key("trae"), Some(Provider::Trae));
        assert_eq!(Provider::from_key("traecli"), Some(Provider::Traecli));
        assert_eq!(
            Provider::HOOK_AGENTS[Provider::HOOK_AGENTS.len() - 2..],
            [Provider::Trae, Provider::Traecli]
        );
        assert_eq!(command_name(Provider::Traecli), Some("traecli"));
        assert_eq!(command_name(Provider::Trae), None);
        assert_eq!(start_arguments(Provider::Traecli, "-go"), vec!["--", "-go"]);
        assert!(start_arguments(Provider::Trae, "go").is_empty());
        assert!(starts_with_prompt(Provider::Traecli));
        assert!(!takes_one_return(Provider::Traecli) && !takes_one_return(Provider::Trae));
        let home = Path::new("/home/someone");
        assert_eq!(
            installer::agent_folder(Provider::Trae, home),
            Some(home.join(".trae"))
        );
        assert_eq!(
            installer::agent_folder(Provider::Traecli, home),
            Some(super::super::trae::cli_folder(home))
        );
        assert_eq!(
            crate::diagnostics::hook_records::hook_file(Provider::Trae, home, "b"),
            Some((home.join(".trae").join("hooks.json"), false))
        );
        assert_eq!(
            crate::diagnostics::hook_records::hook_file(Provider::Traecli, home, "b"),
            Some((super::super::trae::cli_hooks(home), false))
        );
    }

    #[test]
    fn envelopes_are_told_apart() {
        let gemini = envelope(
            "gemini",
            "SessionStart",
            json!({ "session_id": "g", "cwd": "C:/w/app" }),
        );
        assert!(is_envelope(&gemini) && !waits(&gemini));
        let claude =
            serde_json::to_vec(&json!({ "hook_event_name": "Stop", "session_id": "c" })).unwrap();
        assert!(!is_envelope(&claude) && decode(&claude, NOW, ON).is_none());
        assert!(decode(&envelope("claude", "", json!({})), NOW, ON).is_none());
        assert!(waits(&envelope(
            "opencode",
            "",
            json!({ "kind": "permission", "session": "s", "id": "p" })
        )));
        assert!(waits(&envelope(
            "opencode",
            "",
            json!({ "kind": "listen" })
        )));
        assert!(!waits(&envelope(
            "opencode",
            "",
            json!({ "kind": "status" })
        )));
        assert_eq!(decode(&gemini, NOW, ON).unwrap().events[0].id(), "gemini:g");
    }

    #[test]
    fn a_gemini_turn_goes_through_its_phases() {
        let mut t = Tracker::default();
        let ev = |hook: &str, extra: Value| {
            let mut base =
                json!({ "session_id": "g1", "cwd": "C:/w/app", "hook_event_name": hook });
            base.as_object_mut()
                .unwrap()
                .extend(extra.as_object().unwrap().clone());
            envelope("gemini", hook, base)
        };
        feed(&mut t, &ev("SessionStart", json!({})), ON);
        assert_eq!(snap(&mut t, NOW, true).0[0].phase, SessionPhase::Idle);
        feed(
            &mut t,
            &ev("BeforeAgent", json!({ "prompt": "fix it" })),
            ON,
        );
        feed(
            &mut t,
            &ev(
                "BeforeTool",
                json!({ "tool_name": "run_shell_command", "tool_input": { "command": "npm test" } }),
            ),
            ON,
        );
        let s = &snap(&mut t, NOW, true).0[0];
        assert_eq!(s.phase, SessionPhase::RunningTool);
        assert_eq!(s.current_tool.as_ref().unwrap().name, "Bash");
        assert_eq!(
            s.current_tool.as_ref().unwrap().summary.as_deref(),
            Some("npm test")
        );
        feed(
            &mut t,
            &ev(
                "Notification",
                json!({ "notification_type": "ToolPermission", "details": { "type": "exec", "command": "npm test" } }),
            ),
            ON,
        );
        let (sessions, events) = snap(&mut t, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::WaitingPermission);
        // Answered on the island where its terminal takes keys (#417).
        let asked = sessions[0].permission.as_ref().unwrap();
        assert_eq!(
            (asked.tool.as_str(), asked.detail.as_str()),
            ("Bash", "npm test")
        );
        assert!(asked.content.as_ref().is_some_and(|c| c.complete));
        assert!(sessions[0].waiting_for.is_none());
        assert!(matches!(events[0], SessionEvent::NeedsPermission { .. }));
        // Where it takes none, it waits in its terminal, where it is answered.
        let elsewhere = t.snapshot(
            NOW,
            ContentPolicy { previews: true },
            |_| Place {
                host: HostKind::WindowsTerminal,
                takes_keys: false,
                accepts_replies: true,
                host_name: None,
            },
            |_| Some("main".into()),
        );
        assert!(elsewhere.0[0].permission.is_none());
        assert_eq!(
            elsewhere.0[0].waiting_for.as_deref(),
            Some(ANSWER_IN_TERMINAL)
        );
        assert!(elsewhere.0[0].waiting_diffs.is_empty());
        // An edit Gemini asks about shows what it changes.
        feed(
            &mut t,
            &ev(
                "Notification",
                json!({ "notification_type": "ToolPermission", "details": {
                    "type": "edit", "filePath": "C:\\w\\a.ts", "fileName": "a.ts",
                    "originalContent": "a\nb\n", "newContent": "a\nc\n" } }),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut t, NOW, true);
        assert_eq!(sessions[0].permission.as_ref().unwrap().diffs.len(), 1);
        let sessions = t
            .snapshot(
                NOW,
                ContentPolicy { previews: true },
                |_| Place {
                    host: HostKind::WindowsTerminal,
                    takes_keys: false,
                    accepts_replies: true,
                    host_name: None,
                },
                |_| Some("main".into()),
            )
            .0;
        assert!(sessions[0].permission.is_none());
        assert_eq!(sessions[0].waiting_diffs.len(), 1);
        assert_eq!(
            (
                sessions[0].waiting_diffs[0].added,
                sessions[0].waiting_diffs[0].removed
            ),
            (1, 1)
        );
        let value = serde_json::to_value(&sessions[0]).unwrap();
        assert_eq!(value["waitingDiffs"][0]["path"], "C:\\w\\a.ts");
        feed(
            &mut t,
            &ev(
                "AfterTool",
                json!({ "tool_name": "run_shell_command", "tool_input": { "command": "npm test" }, "tool_response": {} }),
            ),
            ON,
        );
        assert_eq!(snap(&mut t, NOW, true).0[0].phase, SessionPhase::Generating);
        feed(
            &mut t,
            &ev("AfterAgent", json!({ "prompt_response": "All green." })),
            ON,
        );
        let (sessions, events) = snap(&mut t, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::Finished);
        assert_eq!(sessions[0].last_text.as_deref(), Some("All green."));
        assert!(matches!(events[0], SessionEvent::Finished { .. }));
        feed(&mut t, &ev("BeforeAgent", json!({ "prompt": "again" })), ON);
        feed(
            &mut t,
            &ev(
                "AfterAgent",
                json!({ "prompt_response": "[no response text]" }),
            ),
            ON,
        );
        assert_eq!(
            snap(&mut t, NOW, true).0[0].last_text.as_deref(),
            Some("All green.")
        );
        feed(&mut t, &ev("SessionEnd", json!({})), ON);
        assert!(snap(&mut t, NOW, true).0.is_empty());
    }

    #[test]
    fn copilot_and_cursor_read_their_own_shapes() {
        let mut t = Tracker::default();
        let base =
            json!({ "sessionId": "c1", "cwd": "C:/w/api", "timestamp": 1_800_000_000_000_i64 });
        let ev = |hook: &str, extra: Value| {
            let mut b = base.clone();
            b.as_object_mut()
                .unwrap()
                .extend(extra.as_object().unwrap().clone());
            envelope("copilot", hook, b)
        };
        feed(
            &mut t,
            &ev("userPromptSubmitted", json!({ "prompt": "go" })),
            ON,
        );
        feed(
            &mut t,
            &ev(
                "preToolUse",
                json!({ "toolName": "bash", "toolArgs": "{\"command\":\"ls\"}" }),
            ),
            ON,
        );
        assert_eq!(
            snap(&mut t, NOW, true).0[0]
                .current_tool
                .as_ref()
                .unwrap()
                .summary
                .as_deref(),
            Some("ls")
        );
        feed(
            &mut t,
            &ev(
                "notification",
                json!({ "notification_type": "permission_prompt", "message": "Allow ls?" }),
            ),
            ON,
        );
        let asked = snap(&mut t, NOW, true).0[0].clone();
        assert_eq!(asked.phase, SessionPhase::WaitingPermission);
        // The card is the tool its preToolUse named, answered on the island (#417).
        let p = asked.permission.as_ref().unwrap();
        assert_eq!(
            (p.tool.as_str(), p.detail.as_str(), p.offers_always),
            ("Bash", "ls", false)
        );
        // Its log tells a moment later that the prompt offers Always (#417).
        let request = p.request_id.clone();
        t.offer_always("copilot:c1", "another");
        assert!(
            !snap(&mut t, NOW, true).0[0]
                .permission
                .as_ref()
                .unwrap()
                .offers_always
        );
        t.offer_always("copilot:c1", &request);
        assert!(
            snap(&mut t, NOW, true).0[0]
                .permission
                .as_ref()
                .unwrap()
                .offers_always
        );
        // A release too old for the island keeps it in the terminal.
        t.keep_in_agent("copilot:c1", &request);
        let kept = snap(&mut t, NOW, true).0[0].clone();
        assert!(kept.permission.is_none());
        assert_eq!(kept.waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        // A prompt with no tool named before reads as its message, and only Deny answers it.
        let mut fresh = Tracker::default();
        feed(
            &mut fresh,
            &ev(
                "notification",
                json!({ "notification_type": "permission_prompt", "message": "Run command: rm a" }),
            ),
            ON,
        );
        let p = snap(&mut fresh, NOW, true).0[0].permission.clone().unwrap();
        assert_eq!(p.tool, "Tool");
        assert!(p.detail.starts_with("Run command: rm a"));
        assert!(
            p.content
                .as_ref()
                .is_some_and(|c| !c.complete && &*c.full == "Run command: rm a")
        );
        feed(
            &mut t,
            &ev(
                "postToolUseFailure",
                json!({ "toolName": "bash", "toolArgs": "{\"command\":\"ls\"}" }),
            ),
            ON,
        );
        let s = &snap(&mut t, NOW, true).0[0];
        assert_eq!(s.phase, SessionPhase::Generating);
        assert!(s.timeline[0].failed);
        assert!(s.permission.is_none());

        let mut k = Tracker::default();
        let cursor = |hook: &str, extra: Value| {
            let mut b = json!({ "conversation_id": "k", "workspace_roots": ["C:/w/site"], "model": "composer-2" });
            b.as_object_mut()
                .unwrap()
                .extend(extra.as_object().unwrap().clone());
            envelope("cursor", hook, b)
        };
        feed(
            &mut k,
            &cursor("beforeSubmitPrompt", json!({ "prompt": "pink" })),
            ON,
        );
        feed(
            &mut k,
            &cursor(
                "postToolUse",
                json!({ "tool_name": "Shell", "tool_input": { "command": "npm run build" }, "duration": 900 }),
            ),
            ON,
        );
        feed(
            &mut k,
            &cursor("afterAgentResponse", json!({ "text": "Done." })),
            ON,
        );
        feed(
            &mut k,
            &cursor("stop", json!({ "status": "completed" })),
            ON,
        );
        let s = &snap(&mut k, NOW, true).0[0];
        assert_eq!(s.project, "site");
        assert_eq!(s.model.as_deref(), Some("composer-2"));
        assert_eq!(s.timeline[0].name, "Bash");
        assert_eq!(s.phase, SessionPhase::Finished);
        assert_eq!(s.last_text.as_deref(), Some("Done."));
        k.prune(NOW + QUIET_FOR + 60.0, |_| true);
        assert!(k.is_empty());
    }

    #[test]
    fn opencode_permissions_are_answered_here() {
        let mut t = Tracker::default();
        let ev = |fields: Value| envelope("opencode", "", fields);
        feed(
            &mut t,
            &ev(json!({ "kind": "created", "session": "s", "directory": "C:/w/cli" })),
            ON,
        );
        feed(
            &mut t,
            &ev(json!({ "kind": "status", "session": "s", "status": "busy" })),
            ON,
        );
        let ask = ev(
            json!({ "kind": "permission", "session": "s", "id": "per", "permission": "bash", "metadata": { "command": "rm -rf build", "commandComplete": true, "commandLength": 12 }, "always": ["rm *"] }),
        );
        assert_eq!(
            decode(&ask, NOW, OFF).unwrap().permission,
            Some(("s".into(), "per".into()))
        );
        feed(&mut t, &ask, OFF);
        let s = &snap(&mut t, NOW, false).0[0];
        assert_eq!(s.phase, SessionPhase::WaitingPermission);
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.detail, "rm -rf build");
        assert!(permission.offers_always);
        assert_eq!(
            opencode_reply(&super::super::hook_message::Decision::Allow).unwrap(),
            br#"{"reply":"once"}"#
        );
        assert_eq!(
            opencode_reply(&super::super::hook_message::Decision::Deny).unwrap(),
            br#"{"reply":"reject"}"#
        );
        feed(
            &mut t,
            &ev(json!({ "kind": "permissionReplied", "session": "s", "id": "per" })),
            ON,
        );
        assert_eq!(snap(&mut t, NOW, true).0[0].phase, SessionPhase::Generating);
        feed(
            &mut t,
            &ev(
                json!({ "kind": "message", "session": "s", "id": "m", "model": "big-pickle", "cost": 0.5, "tokens": { "input": 10, "output": 2, "reasoning": 1, "cache": { "read": 3, "write": 4 } } }),
            ),
            ON,
        );
        feed(
            &mut t,
            &ev(json!({ "kind": "status", "session": "s", "status": "idle" })),
            ON,
        );
        let s = &snap(&mut t, NOW, true).0[0];
        assert_eq!(s.phase, SessionPhase::Finished);
        assert_eq!(s.tokens.output, 3);
        assert_eq!(s.model.as_deref(), Some("big-pickle"));
        assert!(
            decode(&ev(json!({ "kind": "listen" })), NOW, ON)
                .unwrap()
                .listens
        );
    }

    /// OpenCode 2's sessions, told by the same plugin file's other half from
    /// inside OpenCode's background server (#424).
    #[test]
    fn opencode_2_sessions_live_in_its_server() {
        assert!(opencode_served(Some("2.4.6")));
        assert!(opencode_served(Some("v2.0.0")));
        assert!(opencode_served(Some("10.1")));
        assert!(!opencode_served(Some("1.19.6")));
        assert!(!opencode_served(Some("")));
        assert!(!opencode_served(Some("next")));
        assert!(!opencode_served(None));
        let two = |fields: Value| {
            serde_json::to_vec(
                &json!({ "openbar": "opencode", "pid": 4242, "version": "2.4.6", "event": fields }),
            )
            .unwrap()
        };
        let one = |fields: Value| {
            serde_json::to_vec(&json!({ "openbar": "opencode", "pid": 5151, "event": fields }))
                .unwrap()
        };
        let mut t = Tracker::default();
        feed(
            &mut t,
            &two(json!({ "kind": "created", "session": "s2", "directory": "/w/two" })),
            ON,
        );
        feed(
            &mut t,
            &two(
                json!({ "kind": "tool", "session": "s2", "call": "c", "tool": "shell", "status": "running", "input": { "command": "ls" } }),
            ),
            ON,
        );
        feed(
            &mut t,
            &one(json!({ "kind": "created", "session": "s1", "directory": "/w/one" })),
            ON,
        );
        assert!(in_opencode_server(t.entry("opencode:s2").unwrap()));
        assert!(!in_opencode_server(t.entry("opencode:s1").unwrap()));
        let s = snap(&mut t, NOW, true)
            .0
            .into_iter()
            .find(|s| s.id == "opencode:s2")
            .unwrap();
        assert_eq!(s.phase, SessionPhase::RunningTool);
        assert_eq!(s.timeline[0].name, "Bash");
        let ask = two(
            json!({ "kind": "permission", "session": "s2", "id": "per", "permission": "shell", "patterns": ["rm -rf build"], "permissionContentComplete": true, "permissionDetailLength": 12, "metadata": { "command": "rm -rf build", "commandComplete": true, "commandLength": 12 }, "always": ["rm *"] }),
        );
        assert_eq!(
            decode(&ask, NOW, ON).unwrap().permission,
            Some(("s2".into(), "per".into()))
        );
        feed(&mut t, &ask, ON);
        let s = snap(&mut t, NOW, true)
            .0
            .into_iter()
            .find(|s| s.id == "opencode:s2")
            .unwrap();
        let permission = s.permission.unwrap();
        assert_eq!(permission.tool, "Bash");
        assert!(permission.offers_always);
        feed(
            &mut t,
            &two(json!({ "kind": "permissionReplied", "session": "s2", "id": "per" })),
            ON,
        );
        feed(
            &mut t,
            &two(json!({ "kind": "status", "session": "s2", "status": "idle" })),
            ON,
        );
        // The server outlives its sessions: one long quiet leaves; OpenCode 1's stays while it runs.
        t.prune(NOW + QUIET_FOR + 60.0, |_| true);
        assert!(t.entry("opencode:s2").is_none());
        assert!(t.entry("opencode:s1").is_some());
        // A session leaves when the server quits, or when it's deleted.
        feed(
            &mut t,
            &two(json!({ "kind": "status", "session": "s3", "status": "busy" })),
            ON,
        );
        t.prune(NOW, |pid| pid != 4242);
        assert!(t.entry("opencode:s3").is_none());
        feed(
            &mut t,
            &two(json!({ "kind": "created", "session": "s4" })),
            ON,
        );
        feed(
            &mut t,
            &two(json!({ "kind": "deleted", "session": "s4" })),
            ON,
        );
        assert!(t.entry("opencode:s4").is_none());
        assert_eq!(
            decode(&two(json!({ "kind": "deleted", "session": "s5" })), NOW, ON)
                .unwrap()
                .events
                .len(),
            1
        );
    }

    #[test]
    fn sessions_of_a_quit_agent_leave_and_previews_stay_off() {
        let mut t = Tracker::default();
        feed(
            &mut t,
            &envelope(
                "gemini",
                "BeforeAgent",
                json!({ "session_id": "a", "prompt": "secret" }),
            ),
            OFF,
        );
        assert!(snap(&mut t, NOW, false).0[0].chat.is_empty());
        t.prune(NOW, |_| false);
        assert!(t.is_empty());
    }

    #[test]
    fn the_agent_is_the_first_process_above_the_shells() {
        let chain = vec![
            (10, "Openbar.exe".to_owned()),
            (9, "powershell.exe".to_owned()),
            (8, "node.exe".to_owned()),
            (7, "WindowsTerminal.exe".to_owned()),
        ];
        assert_eq!(agent_process(&chain, 3), 8);
        assert_eq!(agent_process(&[], 3), 3);
    }

    #[test]
    fn hooks_go_in_beside_the_persons_own_and_come_out_alone() {
        let exe = Path::new("C:\\Program Files\\Openbar\\Openbar.exe");
        let own = json!({ "hooks": { "BeforeTool": [{ "matcher": "write_file", "hooks": [{ "type": "command", "command": "mine.ps1" }] }] } });
        let installed = installer::gemini_installing(&own, exe, "app");
        let tools = installed
            .pointer("/hooks/BeforeTool")
            .unwrap()
            .as_array()
            .unwrap();
        assert_eq!(tools.len(), 2);
        assert_eq!(
            tools[0],
            own.pointer("/hooks/BeforeTool/0").unwrap().clone()
        );
        let command = installer::command(Provider::Gemini, "BeforeTool", exe, "app");
        if cfg!(windows) {
            assert!(command.starts_with(
                "& \"C:/Program Files/Openbar/Openbar.exe\" --hook --agent gemini --event BeforeTool"
            ));
            // PowerShell waits for the hook only when its output is piped (#417).
            assert!(command.ends_with(" | Write-Output"));
        } else {
            assert!(command.starts_with(
                "'C:\\Program Files\\Openbar\\Openbar.exe' --hook --agent gemini --event BeforeTool"
            ));
        }
        assert_eq!(crate::hooks::installer::removing(&installed, "app"), own);

        let cursor_own = json!({ "version": 1, "hooks": { "stop": [{ "command": "audit.ps1" }] } });
        let cursor = installer::cursor_installing(&cursor_own, exe, "app");
        assert_eq!(
            cursor
                .pointer("/hooks/stop")
                .unwrap()
                .as_array()
                .unwrap()
                .len(),
            2
        );
        assert!(
            installer::command(Provider::Cursor, "beforeSubmitPrompt", exe, "app")
                .contains("--continue")
        );
        assert_eq!(installer::flat_removing(&cursor, "app"), cursor_own);
        assert!(!installer::CURSOR_EVENTS.contains(&"beforeShellExecution"));

        let copilot: Value = serde_json::from_slice(&installer::copilot_file(exe, "app")).unwrap();
        assert_eq!(copilot["version"], 1);
        assert!(copilot["hooks"].get("permissionRequest").is_none());
        assert_eq!(
            copilot["hooks"]["preToolUse"][0]["exec"],
            exe.to_string_lossy().as_ref()
        );

        let plugin =
            String::from_utf8(installer::opencode_file(r"\\.\pipe\openbar-x", "app")).unwrap();
        assert!(plugin.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x""#));
        assert!(!plugin.contains("__OPENBAR"));
    }

    #[test]
    fn found_agents_are_connected_and_switched_off_ones_taken_out() {
        use installer::{State, plan};
        let none = std::collections::HashSet::new();
        let states = |p| match p {
            Provider::Gemini => State::Missing,
            Provider::Copilot => State::Outdated,
            Provider::Opencode => State::Installed,
            _ => State::Unreadable,
        };
        let all = Provider::HOOK_AGENTS;
        assert_eq!(
            plan(&all, &none, states),
            (vec![Provider::Gemini, Provider::Copilot], vec![])
        );
        assert_eq!(plan(&[], &none, states), (vec![], vec![]));
        let hidden: std::collections::HashSet<_> = all.into_iter().collect();
        assert_eq!(
            plan(&all, &hidden, states),
            (vec![], vec![Provider::Copilot, Provider::Opencode])
        );
    }

    #[test]
    fn an_agent_the_person_turned_off_is_left_alone() {
        use crate::diagnostics::hook_records::State as Derived;
        use std::collections::HashSet;
        let none = HashSet::new();
        let found = [
            Provider::Gemini,
            Provider::Copilot,
            Provider::Opencode,
            Provider::Kiro,
            Provider::Qwen,
        ];
        let states = |p| match p {
            Provider::Copilot => Derived::Installed,
            Provider::Opencode => Derived::Unreadable,
            Provider::Qwen => Derived::RemovedByHand,
            _ => Derived::Missing,
        };
        let left = |hidden: &HashSet<Provider>, out: &HashSet<Provider>, repair| {
            installer::left_alone(&found, hidden, states, out, repair)
        };
        // All of them on: the missing ones are about to be connected.
        assert!(left(&none, &none, true).is_empty());
        assert_eq!(left(&none, &none, false), [Provider::Qwen]);
        let gemini = HashSet::from([Provider::Gemini]);
        assert_eq!(left(&gemini, &none, true), [Provider::Gemini]);
        assert_eq!(
            left(&gemini, &HashSet::from([Provider::Kiro]), true),
            [Provider::Gemini, Provider::Kiro]
        );
        // One that isn't here is nobody's to leave alone.
        assert!(installer::left_alone(&[], &gemini, states, &none, true).is_empty());
    }

    #[test]
    fn new_session_starts_each_agent_with_its_prompt() {
        assert_eq!(
            start_arguments(Provider::Gemini, " fix it "),
            ["-i", "fix it"]
        );
        assert_eq!(
            start_arguments(Provider::Copilot, "fix it"),
            ["-i", "fix it"]
        );
        assert_eq!(
            start_arguments(Provider::Opencode, "fix it"),
            ["--prompt", "fix it"]
        );
        assert_eq!(start_arguments(Provider::Cursor, "fix it"), ["fix it"]);
        assert!(start_arguments(Provider::Gemini, "  ").is_empty());
        assert_eq!(command_name(Provider::Cursor), Some("cursor-agent"));
        assert_eq!(command_name(Provider::Claude), None);
    }

    #[test]
    fn the_plugin_is_the_one_the_mac_installs() {
        let mac = include_str!(
            "../../../../Sources/Openbar/Services/ClaudeSessions/AgentOpenCodePlugin.swift"
        );
        assert!(mac.contains(include_str!("opencode-plugin.js")));
    }

    #[test]
    fn the_pi_extension_is_the_one_the_mac_installs() {
        let mac = include_str!(
            "../../../../Sources/Openbar/Services/ClaudeSessions/AgentPiExtension.swift"
        );
        assert!(mac.contains(include_str!("pi-extension.js")));
        let file = String::from_utf8(installer::pi_file(r"\\.\pipe\openbar-x", "app")).unwrap();
        assert!(file.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x""#));
        assert!(file.contains("pi.sendUserMessage") && !file.contains("__OPENBAR"));
    }

    #[test]
    fn the_amp_plugin_is_the_one_the_mac_installs() {
        let mac =
            include_str!("../../../../Sources/Openbar/Services/ClaudeSessions/AgentAmp.swift");
        assert!(mac.contains(include_str!("amp-plugin.js")));
        let file = String::from_utf8(installer::amp_file(r"\\.\pipe\openbar-x", "app")).unwrap();
        assert!(file.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x""#));
        assert!(file.contains("appendUserMessage") && !file.contains("__OPENBAR"));
        // Amp reads a plugin's output as its own: the plugin never prints.
        assert!(!file.contains("console."));
    }

    #[test]
    fn the_commandcode_mod_is_the_one_the_mac_installs() {
        let mac = include_str!(
            "../../../../Sources/Openbar/Services/ClaudeSessions/AgentCommandCode.swift"
        );
        assert!(mac.contains(include_str!("commandcode-mod.ts")));
        let file = String::from_utf8(super::super::commandcode::source(
            r"\\.\pipe\openbar-x",
            "app",
        ))
        .unwrap();
        assert!(file.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x""#));
        assert!(
            file.contains("onPermissionRequest")
                && file.contains("beforeToolCall")
                && file.contains("cmd.prompt.submit")
                && !file.contains("__OPENBAR")
                && !file.contains("console.")
        );
    }

    #[test]
    fn a_commandcode_session_is_told_by_its_mod_and_answered_here() {
        let mut tracker = Tracker::default();
        let session = "0812683e-dadb-4e5d-8f07-c156fb42f24c";
        let id = format!("commandcode:{session}");
        let send = |tracker: &mut Tracker, event: Value, policy: ContentPolicy| {
            let mut event = event;
            event["session"] = json!(session);
            event["directory"] = json!("C:/w/cc-demo");
            feed(tracker, &envelope("commandcode", "", event), policy);
        };
        send(&mut tracker, json!({ "kind": "created" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "model", "model": "mock/mock-model" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "run the tests" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "busy" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "powershell", "status": "running", "input": { "command": "npm test" } }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Commandcode);
        assert_eq!(listed[0].id, id);
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].project, "cc-demo");
        assert_eq!(listed[0].model.as_deref(), Some("mock/mock-model"));
        assert_eq!(
            listed[0].current_tool.as_ref().map(|t| t.name.as_str()),
            Some("PowerShell")
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "powershell", "status": "completed" }),
            ON,
        );
        // An approval, held by the mod until the island answers or lets it go.
        let ask = envelope(
            "commandcode",
            "",
            json!({ "kind": "permission", "session": session, "id": "cc-1", "permission": "shell_command", "permissionContentComplete": true, "patterns": [], "metadata": { "command": "Remove-Item build", "commandComplete": true, "commandLength": 17, "reason": "" }, "always": [] }),
        );
        assert!(waits(&ask));
        assert_eq!(
            decode(&ask, NOW, OFF).unwrap().permission,
            Some((session.into(), "cc-1".into()))
        );
        feed(&mut tracker, &ask, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.phase, SessionPhase::WaitingPermission);
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "Bash");
        assert_eq!(permission.detail, "Remove-Item build");
        assert!(!permission.offers_always);
        assert!(s.waiting_for.is_none());
        // Let go by Open: Command Code asks in its own dialog, which the card points to.
        tracker.move_to_dialog(&id, "cc-1");
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert!(s.permission.is_none());
        assert_eq!(s.waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "cc-1" }),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0[0].waiting_for.is_none());
        // A write shows the file it adds.
        let write = envelope(
            "commandcode",
            "",
            json!({ "kind": "permission", "session": session, "id": "cc-2", "permission": "write_file", "permissionContentComplete": true, "permissionDetailLength": 9, "patterns": ["notes.txt"], "metadata": {}, "always": [], "input": { "file_path": "notes.txt", "content": "hello\n" } }),
        );
        feed(&mut tracker, &write, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "Write");
        assert_eq!(
            permission.diffs.first().map(|d| d.path.as_str()),
            Some("notes.txt")
        );
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "cc-2" }),
            ON,
        );
        // A question, with its options.
        let question = envelope(
            "commandcode",
            "",
            json!({ "kind": "ask", "session": session, "id": "cc-3", "questions": [{ "question": "Which color?", "header": "Color", "multiSelect": false, "options": [{ "label": "Red" }, { "label": "Blue", "description": "cool" }] }] }),
        );
        assert!(waits(&question));
        feed(&mut tracker, &question, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert!(permission.asks_questions());
        assert_eq!(permission.questions[0].options.len(), 2);
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "cc-3" }),
            ON,
        );
        // A plan waits on Command Code's own dialog.
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c9", "tool": "exit_plan_mode", "status": "running" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "question", "id": "cc-4" }),
            ON,
        );
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        assert!(s.permission.is_none());
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "cc-4" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c9", "tool": "exit_plan_mode", "status": "completed" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "All pass." }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "idle" }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert!(listed[0].waiting_for.is_none());
        assert_eq!(listed[0].last_text.as_deref(), Some("All pass."));
        assert!(waits(&envelope(
            "commandcode",
            "",
            json!({ "kind": "listen" })
        )));
        assert!(!waits(&envelope(
            "commandcode",
            "",
            json!({ "kind": "status", "session": session, "status": "busy" })
        )));
        assert!(
            Provider::Commandcode.reports_through_plugin()
                && Provider::Commandcode.answers_permissions()
                && Provider::Commandcode.plugin_waits_for_answers()
                && Provider::Commandcode.installs_hooks()
        );
        assert_eq!(
            Provider::from_key("commandcode"),
            Some(Provider::Commandcode)
        );
        assert_eq!(command_name(Provider::Commandcode), Some("commandcode"));
        assert!(starts_with_prompt(Provider::Commandcode));
        assert_eq!(
            start_arguments(Provider::Commandcode, "update"),
            vec![" update ".to_string()]
        );
        assert!(start_arguments(Provider::Commandcode, "  ").is_empty());
        assert_eq!(name(Provider::Commandcode, "shell_command"), "Bash");
        assert_eq!(name(Provider::Commandcode, "edit_file"), "Edit");
        assert_eq!(name(Provider::Commandcode, "read_file"), "Read");
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Commandcode));
        send(&mut tracker, json!({ "kind": "deleted" }), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn the_ohmypi_extension_is_the_one_the_mac_installs() {
        let mac =
            include_str!("../../../../Sources/Openbar/Services/ClaudeSessions/AgentOhMyPi.swift");
        assert!(mac.contains(include_str!("ohmypi-extension.js")));
        let file =
            String::from_utf8(super::super::ohmypi::source(r"\\.\pipe\openbar-x", "app")).unwrap();
        assert!(file.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x""#));
        assert!(
            file.contains("resolveToolApproval")
                && file.contains("resolvePlanReview")
                && file.contains("pi.sendUserMessage")
                && !file.contains("__OPENBAR")
                && !file.contains("console.")
        );
    }

    #[test]
    fn an_ohmypi_session_is_told_by_its_extension_and_answered_here() {
        let mut tracker = Tracker::default();
        let session = "01a2426c-55b2-77fb-9ccc-1e159b911c2b";
        let id = format!("ohmypi:{session}");
        let send = |tracker: &mut Tracker, event: Value, policy: ContentPolicy| {
            let mut event = event;
            if event.get("session").is_none() {
                event["session"] = json!(session);
            }
            event["directory"] = json!("C:/w/omp-demo");
            feed(tracker, &envelope("ohmypi", "", event), policy);
        };
        send(&mut tracker, json!({ "kind": "created" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "model", "model": "mock-model" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "run the tests" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "busy" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "bash", "status": "running", "input": { "command": "npm test" } }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Ohmypi);
        assert_eq!(listed[0].id, id);
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].project, "omp-demo");
        assert_eq!(listed[0].model.as_deref(), Some("mock-model"));
        assert_eq!(
            listed[0].current_tool.as_ref().map(|t| t.name.as_str()),
            Some("Bash")
        );
        // An approval, held while Oh My Pi's own dialog asks too; Oh My Pi's for-this-session is Always.
        let ask = envelope(
            "ohmypi",
            "",
            json!({ "kind": "permission", "session": session, "id": "c5bd0334", "permission": "bash", "permissionContentComplete": true, "patterns": [], "metadata": { "command": "Remove-Item build", "commandComplete": true, "commandLength": 17 }, "always": ["Approve bash for this session"] }),
        );
        assert!(waits(&ask));
        assert_eq!(
            decode(&ask, NOW, OFF).unwrap().permission,
            Some((session.into(), "c5bd0334".into()))
        );
        feed(&mut tracker, &ask, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.phase, SessionPhase::WaitingPermission);
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "Bash");
        assert_eq!(permission.detail, "Remove-Item build");
        assert!(permission.offers_always);
        assert!(s.waiting_for.is_none());
        // Answered in Oh My Pi first: the extension takes the card back.
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "c5bd0334" }),
            ON,
        );
        assert!(snap(&mut tracker, NOW, false).0[0].permission.is_none());
        // A write shows the file it adds.
        let write = envelope(
            "ohmypi",
            "",
            json!({ "kind": "permission", "session": session, "id": "w-1", "permission": "write", "permissionContentComplete": true, "permissionDetailLength": 15, "patterns": ["Path: notes.txt"], "metadata": {}, "always": [], "input": { "file_path": "notes.txt", "content": "hello\n" } }),
        );
        feed(&mut tracker, &write, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "Write");
        assert_eq!(
            permission.diffs.first().map(|d| d.path.as_str()),
            Some("notes.txt")
        );
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "w-1" }),
            ON,
        );
        // A plan review, titled by its heading.
        let plan = envelope(
            "ohmypi",
            "",
            json!({ "kind": "permission", "session": session, "id": "aec8fc56", "permission": "plan", "permissionContentComplete": true, "permissionDetailLength": 56, "metadata": {}, "always": [], "patterns": ["# Add the button\n\n1. Add the button to the toolbar\n2. Test it\n"] }),
        );
        feed(&mut tracker, &plan, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, tool_summary::PLAN_TOOL);
        assert_eq!(permission.summary.as_deref(), Some("Add the button"));
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "aec8fc56" }),
            ON,
        );
        // A question, with its options.
        let question = envelope(
            "ohmypi",
            "",
            json!({ "kind": "ask", "session": session, "id": "omp-call_45", "questions": [{ "question": "Which color?", "multiSelect": false, "options": [{ "label": "Blue" }, { "label": "Green" }] }] }),
        );
        assert!(waits(&question));
        feed(&mut tracker, &question, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert!(permission.asks_questions());
        assert_eq!(permission.questions[0].options.len(), 2);
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "omp-call_45" }),
            ON,
        );
        // A form the island can't show: a wait answered in Oh My Pi, over once its call ends.
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c9", "tool": "ask", "status": "running" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "question", "id": "omp-call_c9" }),
            ON,
        );
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        assert!(s.permission.is_none());
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c9", "tool": "ask", "status": "completed" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "All pass." }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "idle" }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert!(listed[0].waiting_for.is_none());
        assert_eq!(listed[0].last_text.as_deref(), Some("All pass."));
        // A plan approved into a fresh session: the extension moves the row there.
        send(&mut tracker, json!({ "kind": "deleted" }), ON);
        let next = "01a2426d-3bb6-746e-9c01-234a7d6aee66";
        send(
            &mut tracker,
            json!({ "kind": "created", "session": next }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].id, format!("ohmypi:{next}"));
        assert!(waits(&envelope("ohmypi", "", json!({ "kind": "listen" }))));
        assert!(!waits(&envelope(
            "ohmypi",
            "",
            json!({ "kind": "status", "session": session, "status": "busy" })
        )));
        assert!(
            Provider::Ohmypi.reports_through_plugin()
                && Provider::Ohmypi.answers_permissions()
                && Provider::Ohmypi.plugin_waits_for_answers()
                && Provider::Ohmypi.installs_hooks()
        );
        assert_eq!(Provider::from_key("ohmypi"), Some(Provider::Ohmypi));
        assert_eq!(command_name(Provider::Ohmypi), Some("omp"));
        assert!(starts_with_prompt(Provider::Ohmypi));
        assert_eq!(
            start_arguments(Provider::Ohmypi, "models"),
            vec!["launch".to_string(), "--".to_string(), "models".to_string()]
        );
        assert!(start_arguments(Provider::Ohmypi, "  ").is_empty());
        assert_eq!(name(Provider::Ohmypi, "bash"), "Bash");
        assert_eq!(name(Provider::Ohmypi, "write"), "Write");
        assert_eq!(name(Provider::Ohmypi, "ask"), "AskUserQuestion");
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Ohmypi));
        send(
            &mut tracker,
            json!({ "kind": "deleted", "session": next }),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn the_ohmypi_extension_is_installed_beside_the_persons_own_and_removed_whole() {
        let root = std::env::temp_dir().join(format!("ob-omp-{:x}", rand_id()));
        let home = root.join("home");
        let extensions = super::super::ohmypi::folder(&home).join("extensions");
        std::fs::create_dir_all(&extensions).unwrap();
        std::fs::write(
            extensions.join("mine.ts"),
            "export default function (pi) {}\n",
        )
        .unwrap();
        let endpoint = "/tmp/ob.sock";
        let exe = Path::new("/opt/openbar");
        let state = |e: &str| installer::state(Provider::Ohmypi, &home, exe, e, "app");
        assert_eq!(state(endpoint), installer::State::Missing);
        installer::install(Provider::Ohmypi, &home, exe, endpoint, "app").unwrap();
        assert_eq!(state(endpoint), installer::State::Installed);
        assert_eq!(state("/tmp/other.sock"), installer::State::Outdated);
        let file = super::super::ohmypi::extension_file(&home, "app");
        assert!(file.is_file());
        installer::remove(Provider::Ohmypi, &home, "app").unwrap();
        assert_eq!(state(endpoint), installer::State::Missing);
        assert!(!file.exists());
        let left: Vec<String> = std::fs::read_dir(&extensions)
            .unwrap()
            .filter_map(|e| e.ok())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .collect();
        // Nothing is left that Oh My Pi would load; the person's own is untouched.
        assert!(
            !left
                .iter()
                .any(|n| (n.ends_with(".js") || n.ends_with(".ts")) && n != "mine.ts")
        );
        assert_eq!(
            std::fs::read_to_string(extensions.join("mine.ts")).unwrap(),
            "export default function (pi) {}\n"
        );
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn the_commandcode_mod_is_installed_beside_the_persons_own_and_removed_whole() {
        let root = std::env::temp_dir().join(format!("ob-cc-{:x}", rand_id()));
        let home = root.join("home");
        let mods = super::super::commandcode::folder(&home).join("mods");
        std::fs::create_dir_all(&mods).unwrap();
        std::fs::write(mods.join("mine.ts"), "export default function (cmd) {}\n").unwrap();
        let endpoint = "/tmp/ob.sock";
        let exe = Path::new("/opt/openbar");
        let state = |e: &str| installer::state(Provider::Commandcode, &home, exe, e, "app");
        assert_eq!(state(endpoint), installer::State::Missing);
        installer::install(Provider::Commandcode, &home, exe, endpoint, "app").unwrap();
        assert_eq!(state(endpoint), installer::State::Installed);
        assert_eq!(state("/tmp/other.sock"), installer::State::Outdated);
        let file = super::super::commandcode::mod_file(&home, "app");
        assert!(file.is_file());
        installer::remove(Provider::Commandcode, &home, "app").unwrap();
        assert_eq!(state(endpoint), installer::State::Missing);
        assert!(!file.exists());
        let left: Vec<String> = std::fs::read_dir(&mods)
            .unwrap()
            .filter_map(|e| e.ok())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .collect();
        // A copy is kept that Command Code won't load as a mod; the person's own is untouched.
        assert!(left.iter().any(|n| n.ends_with(".bak")));
        assert!(!left.iter().any(|n| n.ends_with(".ts") && n != "mine.ts"));
        assert_eq!(
            std::fs::read_to_string(mods.join("mine.ts")).unwrap(),
            "export default function (cmd) {}\n"
        );
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn the_deepseek_plugin_is_the_one_the_mac_installs() {
        let mac =
            include_str!("../../../../Sources/Openbar/Services/ClaudeSessions/AgentDeepSeek.swift");
        assert!(mac.contains(include_str!("deepseek-plugin.mjs")));
        let file = String::from_utf8(super::super::deepseek::source(r"\\.\pipe\openbar-x", "app"))
            .unwrap();
        assert!(file.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x""#));
        assert!(
            file.contains("\"approval/request\"")
                && file.contains("\"user-questions/request\"")
                && file.contains("followup")
                && !file.contains("__OPENBAR")
                && !file.contains("console.")
        );
    }

    #[test]
    fn a_deepseek_session_is_told_by_its_plugin_and_answered_here() {
        let mut tracker = Tracker::default();
        let session = "session-6b827d3e-a166-4c6b-954d-e60c4a5910cb";
        let send = |tracker: &mut Tracker, event: Value, policy: ContentPolicy| {
            let mut event = event;
            event["session"] = json!(session);
            event["directory"] = json!("C:/w/dsh-demo");
            feed(tracker, &envelope("deepseek", "", event), policy);
        };
        send(&mut tracker, json!({ "kind": "created" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "client", "client": "web http://127.0.0.1:3080/" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "busy" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "run the tests" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "model", "model": "deepseek-flash" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "pwsh", "status": "running", "input": { "command": "npm test" } }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Deepseek);
        assert_eq!(listed[0].id, format!("deepseek:{session}"));
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].project, "dsh-demo");
        assert_eq!(listed[0].model.as_deref(), Some("deepseek-flash"));
        assert_eq!(listed[0].page.as_deref(), Some("http://127.0.0.1:3080/"));
        let id = format!("deepseek:{session}");
        assert_eq!(
            super::super::deepseek::page(tracker.entry(&id).and_then(|e| e.client.as_deref()))
                .as_deref(),
            Some("http://127.0.0.1:3080/")
        );
        // An approval, held open until the island or the Web UI answers.
        let ask = envelope(
            "deepseek",
            "",
            json!({ "kind": "permission", "session": session, "id": "dsh-1", "permission": "pwsh", "permissionContentComplete": true, "patterns": [], "metadata": { "command": "Remove-Item build", "commandComplete": true, "commandLength": 17 }, "always": [] }),
        );
        assert!(waits(&ask));
        assert_eq!(
            decode(&ask, NOW, OFF).unwrap().permission,
            Some((session.into(), "dsh-1".into()))
        );
        feed(&mut tracker, &ask, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.phase, SessionPhase::WaitingPermission);
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "PowerShell");
        assert_eq!(permission.detail, "Remove-Item build");
        assert!(!permission.offers_always);
        // Answered in the Web UI first: the card goes.
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "dsh-1" }),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0[0].permission.is_none());
        // A question, with its options.
        let question = envelope(
            "deepseek",
            "",
            json!({ "kind": "ask", "session": session, "id": "dsh-2", "questions": [{ "question": "Which color?", "header": "Color", "multiSelect": false, "options": [{ "label": "Red" }, { "label": "Blue", "description": "cool" }] }] }),
        );
        assert!(waits(&question));
        feed(&mut tracker, &question, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert!(permission.asks_questions());
        assert_eq!(permission.questions[0].question, "Which color?");
        assert_eq!(permission.questions[0].options.len(), 2);
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "dsh-2" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "All pass." }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "idle" }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("All pass."));
        assert!(waits(&envelope(
            "deepseek",
            "",
            json!({ "kind": "listen" })
        )));
        assert!(!waits(&envelope(
            "deepseek",
            "",
            json!({ "kind": "client", "session": session, "client": "desktop" })
        )));
        assert!(
            Provider::Deepseek.reports_through_plugin()
                && Provider::Deepseek.answers_permissions()
                && Provider::Deepseek.plugin_waits_for_answers()
                && Provider::Deepseek.installs_hooks()
        );
        assert_eq!(Provider::from_key("deepseek"), Some(Provider::Deepseek));
        assert_eq!(command_name(Provider::Deepseek), Some("dsh"));
        assert!(!starts_with_prompt(Provider::Deepseek));
        assert!(start_arguments(Provider::Deepseek, "fix it").is_empty());
        assert_eq!(name(Provider::Deepseek, "bash"), "Bash");
        assert_eq!(name(Provider::Deepseek, "apply_patch"), "Edit");
        assert_eq!(name(Provider::Deepseek, "subagent"), "Task");
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Deepseek));
        send(&mut tracker, json!({ "kind": "deleted" }), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn the_mimo_plugin_is_the_one_the_mac_installs() {
        let mac =
            include_str!("../../../../Sources/Openbar/Services/ClaudeSessions/AgentMiMo.swift");
        assert!(mac.contains(include_str!("mimo-plugin.js").trim_end()));
        assert_ne!(
            super::super::mimo::source(r"\\.\pipe\openbar-x", "app"),
            installer::opencode_file(r"\\.\pipe\openbar-x", "app")
        );
    }

    #[test]
    fn a_mimo_session_is_told_by_its_plugin_and_answered_here() {
        let mut tracker = Tracker::default();
        let session = "ses_1f0c2a9e4ffeQm3pXr2L7bH1vD";
        let send = |tracker: &mut Tracker, event: Value, policy: ContentPolicy| {
            let mut event = event;
            event["session"] = json!(session);
            event["directory"] = json!("C:/w/mimo-demo");
            feed(tracker, &envelope("mimo", "", event), policy);
        };
        send(&mut tracker, json!({ "kind": "created" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "busy" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "run the tests" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "bash", "status": "running", "input": { "command": "npm test" } }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Mimo);
        assert_eq!(listed[0].id, format!("mimo:{session}"));
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].project, "mimo-demo");
        // A permission, held open until the island or MiMo answers; Always is offered.
        let ask = envelope(
            "mimo",
            "",
            json!({ "kind": "permission", "session": session, "id": "per_1", "permission": "bash", "permissionContentComplete": true, "patterns": ["rm -rf build"], "metadata": { "command": "rm -rf build", "commandComplete": true, "commandLength": 12 }, "always": ["rm *"] }),
        );
        assert!(waits(&ask));
        assert_eq!(
            decode(&ask, NOW, OFF).unwrap().permission,
            Some((session.into(), "per_1".into()))
        );
        feed(&mut tracker, &ask, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.phase, SessionPhase::WaitingPermission);
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "Bash");
        assert_eq!(permission.detail, "rm -rf build");
        assert!(permission.offers_always);
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "per_1" }),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0[0].permission.is_none());
        // A question, held too, with its options.
        let question = envelope(
            "mimo",
            "",
            json!({ "kind": "ask", "session": session, "id": "que_1", "questions": [{ "question": "Which color?", "header": "Color", "multiSelect": false, "options": [{ "label": "Red" }, { "label": "Blue", "description": "cool" }] }] }),
        );
        assert!(waits(&question));
        feed(&mut tracker, &question, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert!(permission.asks_questions());
        assert_eq!(permission.questions[0].question, "Which color?");
        assert_eq!(permission.questions[0].options.len(), 2);
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "que_1" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "All pass." }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "idle" }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("All pass."));
        assert!(waits(&envelope("mimo", "", json!({ "kind": "listen" }))));
        assert!(!waits(&envelope(
            "mimo",
            "",
            json!({ "kind": "status", "session": session, "status": "busy" })
        )));
        // OpenCode's plugin holds no question.
        assert!(!waits(&envelope(
            "opencode",
            "",
            json!({ "kind": "ask", "session": "s", "id": "q", "questions": [] })
        )));
        assert!(
            Provider::Mimo.reports_through_plugin()
                && Provider::Mimo.answers_permissions()
                && Provider::Mimo.plugin_waits_for_answers()
                && Provider::Mimo.plugin_asks_questions()
                && Provider::Mimo.installs_hooks()
        );
        assert_eq!(Provider::from_key("mimo"), Some(Provider::Mimo));
        assert_eq!(command_name(Provider::Mimo), Some("mimo"));
        assert!(starts_with_prompt(Provider::Mimo));
        assert_eq!(
            start_arguments(Provider::Mimo, "fix it"),
            vec!["--prompt".to_string(), "fix it".to_string()]
        );
        assert_eq!(name(Provider::Mimo, "bash"), "Bash");
        assert_eq!(name(Provider::Mimo, "multiedit"), "Edit");
        assert_eq!(name(Provider::Mimo, "question"), "AskUserQuestion");
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Mimo));
        send(&mut tracker, json!({ "kind": "deleted" }), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn an_amp_thread_is_told_by_its_plugin() {
        let mut tracker = Tracker::default();
        let thread = "T-019a7c1e-5b0d-7d3a-9f1e-2c4b8a6d0e11";
        let send = |tracker: &mut Tracker, event: Value, policy: ContentPolicy| {
            let mut event = event;
            event["session"] = json!(thread);
            event["directory"] = json!("C:/w/amp-demo");
            feed(tracker, &envelope("amp", "", event), policy);
        };
        send(&mut tracker, json!({ "kind": "created" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "list the files" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "busy" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "toolu_1", "tool": "shell_command", "status": "running", "input": { "command": "dir" } }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Amp);
        assert_eq!(listed[0].id, format!("amp:{thread}"));
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].project, "amp-demo");
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "toolu_1", "tool": "shell_command", "status": "completed" }),
            ON,
        );
        // Amp's own approval: a wait, answered in Amp.
        send(&mut tracker, json!({ "kind": "question" }), ON);
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingInput);
        assert!(listed[0].permission.is_none());
        send(&mut tracker, json!({ "kind": "permissionReplied" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "message", "id": "m3", "model": "claude-opus-5-5", "tokens": { "input": 1200, "output": 80, "cache": { "read": 900, "write": 300 } } }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "Two files." }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "idle" }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("Two files."));
        assert_eq!(listed[0].model.as_deref(), Some("claude-opus-5-5"));
        // The plugin never holds a tool for the island.
        assert!(!waits(&envelope(
            "amp",
            "",
            json!({ "kind": "permission", "session": thread, "id": "x" })
        )));
        assert!(waits(&envelope("amp", "", json!({ "kind": "listen" }))));
        assert!(
            Provider::Amp.reports_through_plugin()
                && !Provider::Amp.answers_permissions()
                && !Provider::Amp.plugin_waits_for_answers()
        );
        assert_eq!(Provider::from_key("amp"), Some(Provider::Amp));
        assert_eq!(command_name(Provider::Amp), Some("amp"));
        assert!(!starts_with_prompt(Provider::Amp));
        assert!(start_arguments(Provider::Amp, "fix it").is_empty());
        assert_eq!(name(Provider::Amp, "Bash"), "Bash");
        assert_eq!(name(Provider::Amp, "shell_command"), "Bash");
        assert_eq!(name(Provider::Amp, "edit_file"), "Edit");
        assert_eq!(name(Provider::Amp, "create_file"), "Write");
        assert_eq!(name(Provider::Amp, "Read"), "Read");
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Amp));
        assert!(Provider::Amp.installs_hooks());
        send(&mut tracker, json!({ "kind": "deleted" }), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        // Without previews neither the prompt nor the reply nor the title is kept.
        let mut quiet = Tracker::default();
        send(&mut quiet, json!({ "kind": "created" }), OFF);
        send(
            &mut quiet,
            json!({ "kind": "prompt", "text": "secret plan" }),
            OFF,
        );
        send(
            &mut quiet,
            json!({ "kind": "reply", "text": "secret answer" }),
            OFF,
        );
        let (listed, _) = snap(&mut quiet, NOW, false);
        assert!(listed[0].chat.is_empty() && listed[0].last_text.is_none());
    }

    #[test]
    fn amps_plugin_goes_in_and_out_of_its_plugins_folder() {
        // The folder follows XDG_CONFIG_HOME; with one set this would write there.
        if std::env::var_os("XDG_CONFIG_HOME").is_some() {
            return;
        }
        let home = std::env::temp_dir().join(format!("ob-amp-{}", rand_id()));
        let exe = Path::new("/opt/openbar");
        let plugin = installer::amp_plugin(&home, "app");
        assert!(plugin.ends_with(Path::new(".config/amp/plugins/openbar-app.js")));
        let mine = plugin.with_file_name("mine.ts");
        std::fs::create_dir_all(plugin.parent().unwrap()).unwrap();
        std::fs::write(&mine, "export default function (amp) {}\n").unwrap();
        assert_eq!(
            installer::state(Provider::Amp, &home, exe, "/tmp/ob.sock", "app"),
            installer::State::Missing
        );
        installer::install(Provider::Amp, &home, exe, "/tmp/ob.sock", "app").unwrap();
        assert_eq!(
            installer::state(Provider::Amp, &home, exe, "/tmp/ob.sock", "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::state(Provider::Amp, &home, exe, "/tmp/other.sock", "app"),
            installer::State::Outdated
        );
        installer::remove(Provider::Amp, &home, "app").unwrap();
        assert!(!plugin.exists() && mine.exists());
        assert_eq!(
            installer::state(Provider::Amp, &home, exe, "/tmp/ob.sock", "app"),
            installer::State::Missing
        );
        // A file of that name that isn't the island's is left alone.
        std::fs::write(&plugin, "export default function (amp) {}\n").unwrap();
        assert!(installer::install(Provider::Amp, &home, exe, "/tmp/ob.sock", "app").is_err());
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn mimos_plugin_goes_in_and_out_of_its_plugins_folder() {
        // The folder follows MIMOCODE_HOME and XDG_CONFIG_HOME; with one set this would write there.
        if std::env::var_os("XDG_CONFIG_HOME").is_some()
            || std::env::var_os("MIMOCODE_HOME").is_some()
        {
            return;
        }
        let home = std::env::temp_dir().join(format!("ob-mimo-{}", rand_id()));
        let exe = Path::new("/opt/openbar");
        let plugin = super::super::mimo::plugin(&super::super::mimo::folder(&home), "app");
        assert!(plugin.ends_with(Path::new(".config/mimocode/plugins/openbar-app.js")));
        let mine = plugin.with_file_name("mine.ts");
        std::fs::create_dir_all(plugin.parent().unwrap()).unwrap();
        std::fs::write(&mine, "export const Mine = async () => ({})\n").unwrap();
        let state = |endpoint: &str| installer::state(Provider::Mimo, &home, exe, endpoint, "app");
        assert_eq!(state("/tmp/ob.sock"), installer::State::Missing);
        installer::install(Provider::Mimo, &home, exe, "/tmp/ob.sock", "app").unwrap();
        assert_eq!(state("/tmp/ob.sock"), installer::State::Installed);
        assert_eq!(state("/tmp/other.sock"), installer::State::Outdated);
        let code = std::fs::read_to_string(&plugin).unwrap();
        assert!(
            code.contains(r#"openbar: "mimo""#)
                && code.contains(&crate::hooks::installer::marker("app"))
        );
        installer::remove(Provider::Mimo, &home, "app").unwrap();
        assert!(!plugin.exists() && mine.exists());
        assert_eq!(state("/tmp/ob.sock"), installer::State::Missing);
        // A file of that name that isn't the island's is left alone.
        std::fs::write(&plugin, "export const X = 1\n").unwrap();
        assert!(installer::install(Provider::Mimo, &home, exe, "/tmp/ob.sock", "app").is_err());
        // A config folder named by hand takes the plugin in its own `plugins` folder.
        let other = home.join("mh").join("config");
        assert_eq!(
            installer::file_in(Provider::Mimo, &other, "app"),
            Some(other.join("plugins").join("openbar-app.js"))
        );
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn the_kilo_plugin_is_the_one_the_mac_installs() {
        let mac =
            include_str!("../../../../Sources/Openbar/Services/ClaudeSessions/AgentKilo.swift");
        assert!(mac.contains(include_str!("kilo-plugin.js").trim_end()));
        assert_ne!(
            super::super::kilo::source(r"\\.\pipe\openbar-x", "app"),
            installer::opencode_file(r"\\.\pipe\openbar-x", "app")
        );
        assert_ne!(
            super::super::kilo::source(r"\\.\pipe\openbar-x", "app"),
            super::super::mimo::source(r"\\.\pipe\openbar-x", "app")
        );
    }

    #[test]
    fn a_kilo_session_is_told_by_its_plugin_and_answered_here() {
        // As Kilo CLI 7.8.40's events reached the island through the plugin.
        let mut tracker = Tracker::default();
        let session = "ses_dbcf7c787ffeTO60pBf6BPlgY4";
        let send = |tracker: &mut Tracker, event: Value, policy: ContentPolicy| {
            let mut event = event;
            event["session"] = json!(session);
            event["directory"] = json!("C:/w/relay-worker");
            feed(tracker, &envelope("kilo", "", event), policy);
        };
        send(&mut tracker, json!({ "kind": "created" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "client", "client": "cli" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "run echo hello-kilo" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "busy" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "bash", "status": "running", "input": { "command": "echo hello-kilo" } }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Kilo);
        assert_eq!(listed[0].id, format!("kilo:{session}"));
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].project, "relay-worker");
        assert!(listed[0].editor.is_none());
        // A permission, held open until the island or Kilo answers; Always is offered.
        let ask = envelope(
            "kilo",
            "",
            json!({ "kind": "permission", "session": session, "id": "per_1", "permission": "bash", "permissionContentComplete": true, "patterns": ["echo hello-kilo"], "metadata": { "command": "echo hello-kilo", "commandComplete": true, "commandLength": 15 }, "always": ["echo *"] }),
        );
        assert!(waits(&ask));
        assert_eq!(
            decode(&ask, NOW, OFF).unwrap().permission,
            Some((session.into(), "per_1".into()))
        );
        feed(&mut tracker, &ask, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.phase, SessionPhase::WaitingPermission);
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "Bash");
        assert_eq!(permission.detail, "echo hello-kilo");
        assert!(permission.offers_always);
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "per_1" }),
            ON,
        );
        assert!(snap(&mut tracker, NOW, true).0[0].permission.is_none());
        // Questions, held too, with their options.
        let question = envelope(
            "kilo",
            "",
            json!({ "kind": "ask", "session": session, "id": "que_1", "questions": [{ "question": "Which color should the button be?", "header": "Color", "multiSelect": false, "options": [{ "label": "Blue", "description": "Calm" }, { "label": "Green", "description": "Fresh" }] }] }),
        );
        assert!(waits(&question));
        feed(&mut tracker, &question, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert!(permission.asks_questions());
        assert_eq!(permission.questions[0].options.len(), 2);
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "que_1" }),
            ON,
        );
        // Kilo's question after a plan comes as the plan's card, its text read from the plan file.
        let plan = "# Retry failed webhooks\n\n1. Add a backoff helper\n2. Test it\n";
        let card = envelope(
            "kilo",
            "",
            json!({ "kind": "permission", "session": session, "id": "que_2", "permission": "plan", "permissionContentComplete": true, "permissionDetailLength": plan.chars().count(), "patterns": [plan], "metadata": {}, "always": [] }),
        );
        assert!(waits(&card));
        feed(&mut tracker, &card, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, tool_summary::PLAN_TOOL);
        assert!(!permission.asks_questions() && !permission.offers_always);
        assert_eq!(permission.summary.as_deref(), Some("Retry failed webhooks"));
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "que_2" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "Done." }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "idle" }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("Done."));
        assert!(waits(&envelope("kilo", "", json!({ "kind": "listen" }))));
        assert!(!waits(&envelope(
            "kilo",
            "",
            json!({ "kind": "status", "session": session, "status": "busy" })
        )));
        assert!(
            Provider::Kilo.reports_through_plugin()
                && Provider::Kilo.answers_permissions()
                && Provider::Kilo.plugin_waits_for_answers()
                && Provider::Kilo.plugin_asks_questions()
                && Provider::Kilo.installs_hooks()
        );
        assert_eq!(Provider::from_key("kilo"), Some(Provider::Kilo));
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Kilo));
        assert_eq!(command_name(Provider::Kilo), Some("kilo"));
        assert!(starts_with_prompt(Provider::Kilo));
        assert_eq!(
            start_arguments(Provider::Kilo, "fix it"),
            vec!["--prompt".to_string(), "fix it".to_string()]
        );
        assert_eq!(name(Provider::Kilo, "bash"), "Bash");
        assert_eq!(name(Provider::Kilo, "apply_patch"), "Edit");
        assert_eq!(name(Provider::Kilo, "question"), "AskUserQuestion");
        assert_eq!(name(Provider::Kilo, "plan"), "ExitPlanMode");
        assert_eq!(name(Provider::Kilo, "external_directory"), "Folder");
        // A terminal shows one session: the plugin takes the others, done, off the island.
        send(&mut tracker, json!({ "kind": "deleted" }), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn a_kilo_session_in_an_editor_names_it_and_goes_once_quiet() {
        let mut tracker = Tracker::default();
        let session = "ses_vscode1";
        let send = |tracker: &mut Tracker, event: Value| {
            let mut event = event;
            event["session"] = json!(session);
            event["directory"] = json!("C:/w/relay-worker");
            feed(tracker, &envelope("kilo", "", event), ON);
        };
        send(&mut tracker, json!({ "kind": "created" }));
        send(
            &mut tracker,
            json!({ "kind": "client", "client": "vscode" }),
        );
        send(&mut tracker, json!({ "kind": "status", "status": "busy" }));
        send(&mut tracker, json!({ "kind": "status", "status": "idle" }));
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].editor.as_deref(), Some("VS Code"));
        tracker.prune(NOW + 60.0, |_| true);
        assert_eq!(snap(&mut tracker, NOW, true).0.len(), 1);
        tracker.prune(NOW + QUIET_FOR * 2.0, |_| true);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        // A terminal's session stays as long as its kilo runs.
        let mut cli = Tracker::default();
        feed(
            &mut cli,
            &envelope("kilo", "", json!({ "kind": "created", "session": "s1" })),
            ON,
        );
        feed(
            &mut cli,
            &envelope(
                "kilo",
                "",
                json!({ "kind": "client", "session": "s1", "client": "cli" }),
            ),
            ON,
        );
        cli.prune(NOW + QUIET_FOR * 2.0, |_| true);
        assert_eq!(snap(&mut cli, NOW, true).0.len(), 1);
        cli.prune(NOW, |_| false);
        assert!(snap(&mut cli, NOW, true).0.is_empty());
    }

    #[test]
    fn a_kilo_desktop_session_is_the_apps_and_goes_once_quiet() {
        // Kilo Desktop runs one `kilo serve` for all its sessions (#640).
        let mut tracker = Tracker::default();
        let send = |tracker: &mut Tracker, session: &str, event: Value| {
            let mut event = event;
            event["session"] = json!(session);
            event["directory"] = json!("/home/a/relay-worker");
            feed(tracker, &envelope("kilo", "", event), ON);
        };
        for session in ["ses_a", "ses_b"] {
            send(&mut tracker, session, json!({ "kind": "created" }));
            send(
                &mut tracker,
                session,
                json!({ "kind": "client", "client": "desktop" }),
            );
            send(
                &mut tracker,
                session,
                json!({ "kind": "status", "status": "busy" }),
            );
            send(
                &mut tracker,
                session,
                json!({ "kind": "status", "status": "idle" }),
            );
        }
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 2);
        assert!(
            listed
                .iter()
                .all(|s| s.editor.as_deref() == Some("Kilo Desktop"))
        );
        tracker.prune(NOW + 60.0, |_| true);
        assert_eq!(snap(&mut tracker, NOW, true).0.len(), 2);
        tracker.prune(NOW + QUIET_FOR * 2.0, |_| true);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn kilos_plugin_goes_in_and_out_of_its_plugins_folder() {
        // The folder follows XDG_CONFIG_HOME; with it set this would write there.
        if std::env::var_os("XDG_CONFIG_HOME").is_some() {
            return;
        }
        let home = std::env::temp_dir().join(format!("ob-kilo-{}", rand_id()));
        let exe = Path::new("/opt/openbar");
        let plugin = super::super::kilo::plugin(&super::super::kilo::folder(&home), "app");
        assert!(plugin.ends_with(Path::new(".config/kilo/plugins/openbar-app.js")));
        let mine = plugin.with_file_name("mine.ts");
        std::fs::create_dir_all(plugin.parent().unwrap()).unwrap();
        std::fs::write(&mine, "export const Mine = async () => ({})\n").unwrap();
        let state = |endpoint: &str| installer::state(Provider::Kilo, &home, exe, endpoint, "app");
        assert_eq!(state("/tmp/ob.sock"), installer::State::Missing);
        installer::install(Provider::Kilo, &home, exe, "/tmp/ob.sock", "app").unwrap();
        assert_eq!(state("/tmp/ob.sock"), installer::State::Installed);
        assert_eq!(state("/tmp/other.sock"), installer::State::Outdated);
        let code = std::fs::read_to_string(&plugin).unwrap();
        assert!(
            code.contains(r#"openbar: "kilo""#)
                && code.contains(&crate::hooks::installer::marker("app"))
        );
        installer::remove(Provider::Kilo, &home, "app").unwrap();
        assert!(!plugin.exists() && mine.exists());
        assert_eq!(state("/tmp/ob.sock"), installer::State::Missing);
        // A file of that name that isn't the island's is left alone.
        std::fs::write(&plugin, "export const X = 1\n").unwrap();
        assert!(installer::install(Provider::Kilo, &home, exe, "/tmp/ob.sock", "app").is_err());
        // A `KILO_CONFIG_DIR` named by hand takes the plugin in its own `plugins` folder.
        let other = home.join("kilo-config");
        assert_eq!(
            installer::file_in(Provider::Kilo, &other, "app"),
            Some(other.join("plugins").join("openbar-app.js"))
        );
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Kilo));
        // Kilo's config folder, made by kilo or an extension's engine on first run, says it's here.
        assert!(installer::is_present(Provider::Kilo, &home));
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn kimi_code_is_found_by_its_config_when_only_the_app_is_installed() {
        if std::env::var_os("KIMI_CODE_HOME").is_some()
            || super::command_name(Provider::Kimi)
                .and_then(crate::agent_usage::agent_executable)
                .is_some()
        {
            return;
        }
        let home = std::env::temp_dir().join(format!("ob-kimi-present-{}", rand_id()));
        std::fs::create_dir_all(&home).unwrap();
        // Nothing there, and checking makes nothing: `.kimi-code` isn't created.
        assert!(!installer::is_present(Provider::Kimi, &home));
        assert!(!home.join(".kimi-code").exists());
        // The folder alone doesn't say it ran.
        std::fs::create_dir_all(home.join(".kimi-code")).unwrap();
        assert!(!installer::is_present(Provider::Kimi, &home));
        // The config the Kimi Code app writes is enough, and hooks get planned in.
        let config = home.join(".kimi-code").join("config.toml");
        std::fs::write(&config, "model = \"k3\"\n").unwrap();
        assert!(installer::is_present(Provider::Kimi, &home));
        let (install, remove) =
            installer::plan(&[Provider::Kimi], &std::collections::HashSet::new(), |_| {
                installer::State::Missing
            });
        assert!(install.contains(&Provider::Kimi) && remove.is_empty());
        std::fs::remove_file(&config).unwrap();
        assert!(!installer::is_present(Provider::Kimi, &home));
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn kilos_settings_name_the_plugin_while_kilo_has_no_package() {
        if std::env::var_os("XDG_CONFIG_HOME").is_some() {
            return;
        }
        let exe = Path::new("/opt/openbar");
        let at = |home: &Path, name: &str| home.join(".config/kilo").join(name);
        let read = |path: PathBuf| std::fs::read_to_string(path).unwrap_or_default();
        let state =
            |home: &Path| installer::state(Provider::Kilo, home, exe, "/tmp/ob.sock", "app");
        let install =
            |home: &Path| installer::install(Provider::Kilo, home, exe, "/tmp/ob.sock", "app");
        let remove = |home: &Path| installer::remove(Provider::Kilo, home, "app").unwrap();
        let fresh = || {
            let home = std::env::temp_dir().join(format!("ob-kilo-named-{}", rand_id()));
            std::fs::create_dir_all(home.join(".config/kilo")).unwrap();
            home
        };
        let (named, loaded) = ("openbar/openbar-app.js", "plugins/openbar-app.js");

        // Nothing there yet: a settings file of the island's, gone again with it.
        let home = fresh();
        assert_eq!(state(&home), installer::State::Missing);
        install(&home).unwrap();
        assert_eq!(state(&home), installer::State::Installed);
        assert!(at(&home, named).exists() && !at(&home, loaded).exists());
        assert_eq!(
            read(at(&home, "kilo.jsonc")),
            "{\n  \"plugin\": [\"./openbar/openbar-app.js\"]\n}\n"
        );
        assert_eq!(
            installer::file(Provider::Kilo, &home, "app", None),
            Some(at(&home, named))
        );
        remove(&home);
        assert!(!at(&home, named).exists() && !at(&home, "kilo.jsonc").exists());
        assert_eq!(state(&home), installer::State::Missing);

        // The person's own settings keep all they had.
        let mine = "{\n  // my model\n  \"model\": \"a/b\",\n  \"plugin\": [\"x\"], // mine\n}\n";
        std::fs::write(at(&home, "kilo.json"), "{\"plugin\": [\"older\"]}").unwrap();
        std::fs::write(at(&home, "kilo.jsonc"), mine).unwrap();
        install(&home).unwrap();
        assert_eq!(
            read(at(&home, "kilo.jsonc")),
            mine.replace("[\"x\"]", "[\"x\", \"./openbar/openbar-app.js\"]")
        );
        assert_eq!(state(&home), installer::State::Installed);
        // Taken out by the person, or hidden behind a later file's list, it is off.
        std::fs::write(at(&home, "opencode.json"), "{\"plugin\": []}").unwrap();
        assert_eq!(state(&home), installer::State::Missing);
        install(&home).unwrap();
        assert_eq!(state(&home), installer::State::Installed);
        remove(&home);
        assert_eq!(read(at(&home, "kilo.jsonc")), mine);
        assert_eq!(read(at(&home, "opencode.json")), "{\"plugin\": []}");
        assert_eq!(read(at(&home, "kilo.json")), "{\"plugin\": [\"older\"]}");
        let _ = std::fs::remove_dir_all(&home);

        // Settings the island can't read stay as they are, and the plugin waits for them.
        let home = fresh();
        std::fs::write(at(&home, "kilo.jsonc"), "{ broken").unwrap();
        assert_eq!(state(&home), installer::State::Unreadable);
        assert!(install(&home).is_err());
        assert!(!at(&home, loaded).exists() && !at(&home, named).exists());
        assert_eq!(read(at(&home, "kilo.jsonc")), "{ broken");
        // Put right, it goes in by itself.
        std::fs::write(at(&home, "kilo.jsonc"), "{}").unwrap();
        assert_eq!(state(&home), installer::State::Missing);
        install(&home).unwrap();
        assert!(!at(&home, loaded).exists() && at(&home, named).exists());
        // Broken again, as in the middle of an edit: nothing moves, so no entry is left without its file.
        std::fs::write(at(&home, "kilo.jsonc"), "{\"plugin\": [").unwrap();
        assert_eq!(state(&home), installer::State::Unreadable);
        assert!(install(&home).is_err());
        assert!(installer::remove(Provider::Kilo, &home, "app").is_err());
        assert!(at(&home, named).exists() && !at(&home, loaded).exists());
        std::fs::write(at(&home, "kilo.jsonc"), "{}").unwrap();
        // Another build's plugin is no plugin of the person's.
        let other = installer::file(Provider::Kilo, &home, "app", None).unwrap();
        std::fs::create_dir_all(at(&home, "plugins")).unwrap();
        std::fs::copy(other, at(&home, "plugins/openbar-dev.js")).unwrap();
        install(&home).unwrap();
        assert!(at(&home, named).exists() && !at(&home, loaded).exists());
        std::fs::remove_file(at(&home, "plugins/openbar-dev.js")).unwrap();
        // Once Kilo has the package, the folder will do, and the settings are the person's again.
        std::fs::create_dir_all(at(&home, "node_modules/@kilocode/plugin")).unwrap();
        assert_eq!(state(&home), installer::State::Installed);
        install(&home).unwrap();
        assert!(at(&home, loaded).exists() && !at(&home, named).exists());
        assert_eq!(read(at(&home, "kilo.jsonc")), "{}");
        let _ = std::fs::remove_dir_all(&home);

        // Two builds of the island: the person's list outlasts both, whichever goes first.
        let home = fresh();
        let mine = "{\n  \"plugin\": [ // mine\n  ]\n}\n";
        std::fs::write(at(&home, "kilo.jsonc"), mine).unwrap();
        for app in ["app", "dev"] {
            installer::install(Provider::Kilo, &home, exe, "/tmp/ob.sock", app).unwrap();
        }
        for app in ["app", "dev"] {
            installer::remove(Provider::Kilo, &home, app).unwrap();
        }
        assert_eq!(read(at(&home, "kilo.jsonc")), mine);
        let _ = std::fs::remove_dir_all(&home);

        // A folder named by hand has the wait either way.
        let home = fresh();
        let other = home.join("kilo-config");
        installer::install_in(
            Provider::Kilo,
            &home,
            exe,
            "/tmp/ob.sock",
            "app",
            Some(&other),
        )
        .unwrap();
        assert!(other.join(loaded).exists() && !other.join("kilo.jsonc").exists());
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn the_openclaw_plugin_is_the_one_the_mac_installs() {
        let mac = include_str!(
            "../../../../Sources/Openbar/Services/ClaudeSessions/AgentOpenClawPlugin.swift"
        );
        assert!(mac.contains(include_str!("openclaw-plugin.js")));
        let file = String::from_utf8(super::super::openclaw::source(r"\\.\pipe\openbar-x", "app"))
            .unwrap();
        assert!(file.contains(r#"const SOCKET = "\\\\.\\pipe\\openbar-x""#));
        assert!(
            file.contains("approval.resolve")
                && file.contains("chat.send")
                && !file.contains("__OPENBAR")
        );
    }

    #[test]
    fn an_openclaw_session_is_told_by_its_plugin_and_answered_here() {
        let mut tracker = Tracker::default();
        let send = |tracker: &mut Tracker, event: Value, policy| {
            let mut event = event;
            event["session"] = json!("agent:main:main");
            event["directory"] = json!("C:/Users/a/.openclaw/workspace");
            feed(tracker, &envelope("openclaw", "", event), policy);
        };
        send(&mut tracker, json!({ "kind": "created" }), ON);
        send(
            &mut tracker,
            json!({ "kind": "model", "model": "gpt-5.5" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "busy" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "clean the build" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "exec", "status": "running", "input": { "command": "rm -rf build" } }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Openclaw);
        assert_eq!(listed[0].id, "openclaw:agent:main:main");
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].model.as_deref(), Some("gpt-5.5"));
        // The gateway's exec approval, held open until the island answers.
        let ask = envelope(
            "openclaw",
            "",
            json!({ "kind": "permission", "session": "agent:main:main", "id": "ap1", "permission": "exec", "permissionContentComplete": true, "patterns": [], "metadata": { "command": "rm -rf build", "commandComplete": true, "commandLength": 12 }, "always": ["*"] }),
        );
        assert!(waits(&ask));
        assert_eq!(
            decode(&ask, NOW, OFF).unwrap().permission,
            Some(("agent:main:main".into(), "ap1".into()))
        );
        feed(&mut tracker, &ask, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert_eq!(s.phase, SessionPhase::WaitingPermission);
        let permission = s.permission.as_ref().unwrap();
        assert_eq!(permission.tool, "Bash");
        assert_eq!(permission.detail, "rm -rf build");
        assert!(permission.offers_always);
        // Answered in the Control UI or a chat app: the island lets it go.
        send(
            &mut tracker,
            json!({ "kind": "permissionReplied", "id": "ap1" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "exec", "status": "completed" }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "Cleaned." }),
            ON,
        );
        send(
            &mut tracker,
            json!({ "kind": "status", "status": "idle" }),
            ON,
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("Cleaned."));
        // A plugin approval with no Always offers none.
        let plugin_ask = envelope(
            "openclaw",
            "",
            json!({ "kind": "permission", "session": "agent:main:main", "id": "plugin:x", "permission": "browser", "permissionContentComplete": true, "permissionDetailLength": 11, "patterns": ["Open a page"], "metadata": {}, "always": [] }),
        );
        feed(&mut tracker, &plugin_ask, OFF);
        let s = &snap(&mut tracker, NOW, false).0[0];
        assert!(!s.permission.as_ref().unwrap().offers_always);
        assert!(waits(&envelope(
            "openclaw",
            "",
            json!({ "kind": "listen" })
        )));
        assert!(
            Provider::Openclaw.reports_through_plugin()
                && Provider::Openclaw.answers_permissions()
                && Provider::Openclaw.plugin_waits_for_answers()
        );
        assert_eq!(Provider::from_key("openclaw"), Some(Provider::Openclaw));
        assert_eq!(command_name(Provider::Openclaw), Some("openclaw"));
        assert_eq!(
            start_arguments(Provider::Openclaw, ""),
            vec!["tui".to_string()]
        );
        assert_eq!(
            start_arguments(Provider::Openclaw, "fix it"),
            vec!["tui".to_string(), "--message".into(), "fix it".into()]
        );
        assert_eq!(name(Provider::Openclaw, "exec"), "Bash");
        send(&mut tracker, json!({ "kind": "deleted" }), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn a_pi_session_is_told_by_its_extension() {
        let mut tracker = Tracker::default();
        let send = |tracker: &mut Tracker, event: Value| {
            let mut event = event;
            event["session"] = json!("p1");
            event["directory"] = json!("C:/w/pi-app");
            feed(tracker, &envelope("pi", "", event), ON);
        };
        send(&mut tracker, json!({ "kind": "created" }));
        send(
            &mut tracker,
            json!({ "kind": "model", "model": "claude-sonnet-4-5" }),
        );
        send(
            &mut tracker,
            json!({ "kind": "prompt", "text": "list the files" }),
        );
        send(&mut tracker, json!({ "kind": "status", "status": "busy" }));
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "bash", "status": "running", "input": { "command": "ls -la" } }),
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].provider, Provider::Pi);
        assert_eq!(listed[0].id, "pi:p1");
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].model.as_deref(), Some("claude-sonnet-4-5"));
        send(
            &mut tracker,
            json!({ "kind": "tool", "call": "c1", "tool": "bash", "status": "completed" }),
        );
        send(
            &mut tracker,
            json!({ "kind": "reply", "text": "Here they are." }),
        );
        send(&mut tracker, json!({ "kind": "question" }));
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingInput);
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        send(&mut tracker, json!({ "kind": "permissionReplied" }));
        send(&mut tracker, json!({ "kind": "status", "status": "idle" }));
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("Here they are."));
        // Pi asks no permission of its own; only OpenCode's plugin waits on one.
        send(
            &mut tracker,
            json!({ "kind": "permission", "id": "x", "permission": "bash" }),
        );
        assert!(snap(&mut tracker, NOW, true).0[0].permission.is_none());
        assert!(waits(&envelope("pi", "", json!({ "kind": "listen" }))));
        assert!(!waits(&envelope(
            "pi",
            "",
            json!({ "kind": "permission", "session": "p1", "id": "x" })
        )));
        assert!(
            decode(&envelope("pi", "", json!({ "kind": "listen" })), NOW, ON)
                .unwrap()
                .listens
        );
        assert!(Provider::Pi.reports_through_plugin() && !Provider::Pi.answers_permissions());
        send(&mut tracker, json!({ "kind": "deleted" }));
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn a_vibe_session_is_told_by_its_hooks() {
        let mut tracker = Tracker::default();
        let send = |tracker: &mut Tracker, hook: &str, fields: Value| {
            let mut event = json!({ "session_id": "v1", "cwd": "C:/w/vibe-app", "parent_session_id": null,
                                     "transcript_path": "C:/vibe/logs/session/unified/v1", "hook_event_name": hook });
            for (k, v) in fields.as_object().unwrap() {
                event[k] = v.clone();
            }
            feed(tracker, &envelope("vibe", hook, event), ON);
        };
        send(
            &mut tracker,
            "session_start",
            json!({ "model": "mistral-medium-3.5" }),
        );
        send(
            &mut tracker,
            "pre_agent",
            json!({ "prompt": "fix the tests" }),
        );
        send(
            &mut tracker,
            "pre_tool",
            json!({ "tool_name": "file_system.bash", "tool_call_id": "call_1", "tool_input": { "command": "npm test" } }),
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].provider, Provider::Vibe);
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].current_tool.as_ref().unwrap().name, "Bash");
        assert_eq!(listed[0].current_tool.as_ref().unwrap().id, "call_1");
        assert_eq!(listed[0].model.as_deref(), Some("mistral-medium-3.5"));
        send(
            &mut tracker,
            "notification",
            json!({ "notification_type": "approval_requested", "tool_name": "file_system.bash", "message": "Vibe needs your approval" }),
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        assert!(listed[0].permission.is_none());
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        send(
            &mut tracker,
            "post_tool",
            json!({ "tool_name": "file_system.bash", "tool_call_id": "call_1", "tool_input": { "command": "npm test" }, "tool_status": "failure" }),
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert!(listed[0].timeline.last().unwrap().failed);
        // A subagent adds no row.
        feed(
            &mut tracker,
            &envelope(
                "vibe",
                "pre_tool",
                json!({ "session_id": "sub", "parent_session_id": "v1", "tool_name": "file_system.read_file" }),
            ),
            ON,
        );
        assert_eq!(snap(&mut tracker, NOW, true).0.len(), 1);
        send(
            &mut tracker,
            "notification",
            json!({ "notification_type": "turn_completed" }),
        );
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::Finished
        );
        let decoded = decode(
            &envelope(
                "vibe",
                "notification",
                json!({ "session_id": "v1", "transcript_path": "C:/x" }),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert_eq!(decoded.transcript.as_deref(), Some("C:/x"));
        send(&mut tracker, "session_end", json!({ "reason": "exit" }));
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
    }

    #[test]
    fn a_devin_session_is_told_by_its_hooks_and_its_claude_hooks_are_not() {
        let mut tracker = Tracker::default();
        let send = |tracker: &mut Tracker, hook: &str, fields: Value| {
            let mut event =
                json!({ "session_id": "d1", "prompt_id": "t1", "hook_event_name": hook });
            for (k, v) in fields.as_object().unwrap() {
                event[k] = v.clone();
            }
            feed(tracker, &envelope("devin", hook, event), ON);
        };
        send(&mut tracker, "SessionStart", json!({ "source": "startup" }));
        send(
            &mut tracker,
            "UserPromptSubmit",
            json!({ "prompt": "add a test" }),
        );
        send(
            &mut tracker,
            "PreToolUse",
            json!({ "tool_name": "exec", "tool_input": { "command": "cargo test" } }),
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].provider, Provider::Devin);
        assert_eq!(listed[0].current_tool.as_ref().unwrap().name, "Bash");
        send(
            &mut tracker,
            "PermissionRequest",
            json!({ "tool_name": "exec", "tool_input": { "command": "git push" } }),
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        assert!(listed[0].permission.is_none());
        send(
            &mut tracker,
            "PostToolUse",
            json!({ "tool_name": "exec", "tool_input": { "command": "cargo test" }, "tool_response": { "success": false } }),
        );
        let (listed, _) = snap(&mut tracker, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert!(listed[0].timeline[0].failed);
        send(
            &mut tracker,
            "PreToolUse",
            json!({ "tool_name": "ask_user_question", "tool_input": {} }),
        );
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::WaitingInput
        );
        send(
            &mut tracker,
            "PostToolUse",
            json!({ "tool_name": "ask_user_question", "tool_input": {} }),
        );
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::Generating
        );
        send(&mut tracker, "Stop", json!({}));
        assert_eq!(
            snap(&mut tracker, NOW, true).0[0].phase,
            SessionPhase::Finished
        );
        send(&mut tracker, "SessionEnd", json!({}));
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        assert!(!waits(&envelope(
            "devin",
            "PermissionRequest",
            json!({ "session_id": "d1" })
        )));

        let devin = serde_json::to_vec(
            &json!({ "hook_event_name": "PreToolUse", "session_id": "d", "prompt_id": "t" }),
        )
        .unwrap();
        let claude = serde_json::to_vec(&json!({ "hook_event_name": "PreToolUse", "session_id": "c", "prompt_id": "t", "transcript_path": "C:/t.jsonl" })).unwrap();
        assert!(is_devin_payload(&devin) && !is_devin_payload(&claude));
        assert!(
            is_devin_process("devin.exe")
                && is_devin_process("Devin")
                && !is_devin_process("claude.exe")
        );
        assert!(!is_devin_process("devinci.exe"));
    }

    #[test]
    fn vibe_hooks_go_after_the_persons_own_and_come_out_alone() {
        let exe = Path::new("C:/Users/me/AppData/Local/Openbar/Openbar.exe");
        let own = "[[hooks]]\nname = \"lint\"\ntype = \"post_agent\"\ncommand = \"eslint .\"\n";
        let installed = installer::vibe_installing(Some(own), exe, "app");
        assert!(installed.starts_with(own));
        assert_eq!(
            installed.matches("[[hooks]]").count(),
            1 + installer::VIBE_EVENTS.len()
        );
        assert!(installed.contains("name = \"openbar-app-pre_tool\""));
        // Every line the island adds is a TOML table, key or comment, never a bare word.
        for line in installed.lines().skip(own.lines().count()) {
            let line = line.trim();
            assert!(
                line.is_empty()
                    || line.starts_with('#')
                    || line.starts_with("[[hooks]]")
                    || line.contains(" = "),
                "not TOML: {line}"
            );
        }
        let again = installer::vibe_installing(Some(&installed), exe, "app");
        assert_eq!(again, installed);
        assert_eq!(
            installer::vibe_removing(&installed, "app").as_deref(),
            Some(own)
        );
        assert_eq!(installer::vibe_removing(own, "app"), None);
        let both = installer::vibe_installing(Some(&installed), exe, "other");
        assert_eq!(
            installer::vibe_removing(&both, "app")
                .unwrap()
                .matches("[[hooks]]")
                .count(),
            1 + installer::VIBE_EVENTS.len()
        );
        assert!(installer::vibe_inline("hooks = [{ name = \"x\" }]\n"));
        assert!(!installer::vibe_inline(own));
        assert_eq!(installer::toml_string("a\"b\\c\nd"), r#""a\"b\\c\nd""#);
        // A path with no space runs as it is in Git Bash, PowerShell and cmd.
        let command = installer::portable_command(Provider::Vibe, "pre_tool", exe, "app");
        assert!(command.starts_with(
            "C:/Users/me/AppData/Local/Openbar/Openbar.exe --hook --agent vibe --event pre_tool "
        ));
        assert!(!command.contains('"') && !command.starts_with('&'));
        // One that keeps a space falls back to the quoted form: PowerShell's
        // on Windows, a POSIX shell's elsewhere.
        let spaced = installer::portable_command(
            Provider::Vibe,
            "pre_tool",
            Path::new("Z:/No Such Folder/Openbar.exe"),
            "app",
        );
        assert!(spaced.starts_with(if cfg!(windows) { "& \"" } else { "'Z:/No Such" }));
    }

    #[test]
    fn devin_hooks_go_beside_the_persons_own_and_come_out_alone() {
        let exe = Path::new("C:/Openbar/Openbar.exe");
        let own = json!({ "version": 1, "permission_mode": "auto",
                          "hooks": { "PreToolUse": [{ "matcher": "exec", "hooks": [{ "type": "command", "command": "guard.ps1" }] }] } });
        let installed = installer::devin_installing(&own, exe, "app");
        let pre = installed
            .pointer("/hooks/PreToolUse")
            .unwrap()
            .as_array()
            .unwrap();
        assert_eq!(pre.len(), 2);
        assert_eq!(pre[0], own.pointer("/hooks/PreToolUse/0").unwrap().clone());
        assert_eq!(installed["permission_mode"], "auto");
        assert_eq!(
            installed["hooks"].as_object().unwrap().len(),
            installer::DEVIN_EVENTS.len()
        );
        assert_eq!(crate::hooks::installer::removing(&installed, "app"), own);
        assert_eq!(
            installer::devin_installing(&json!({}), exe, "app")["version"],
            1
        );
        let devin = installer::portable_command(Provider::Devin, "PermissionRequest", exe, "app");
        assert!(
            devin.starts_with(
                "C:/Openbar/Openbar.exe --hook --agent devin --event PermissionRequest"
            )
        );
    }

    #[test]
    fn a_vibe_log_ends_on_its_last_reply() {
        let history = br#"[{"message":{"content":[{"text":"list","type":"text"}],"role":"user"},"source":"history"},{"message":{"content":[{"type":"tool_call","name":"bash"}],"role":"assistant"},"source":"history"},{"message":{"content":[{"text":"Done: the folder holds the files. ","type":"text"}],"role":"assistant"},"source":"history"}]"#;
        assert_eq!(
            vibe_chunk_reply(history).as_deref(),
            Some("Done: the folder holds the files.")
        );
        assert_eq!(vibe_chunk_reply(b"not json"), None);
        let folder = std::env::temp_dir().join(format!("ob-vibe-{}", std::process::id()));
        std::fs::create_dir_all(folder.join("chunks")).unwrap();
        std::fs::write(folder.join("chunks").join("b.json"), history).unwrap();
        std::fs::write(
            folder.join("chunks").join("c.json"),
            br#"[{"type":"notice"}]"#,
        )
        .unwrap();
        assert_eq!(
            vibe_last_reply(&folder).as_deref(),
            Some("Done: the folder holds the files.")
        );
        assert_eq!(vibe_last_reply(&folder.join("missing")), None);
        let _ = std::fs::remove_dir_all(&folder);
    }

    #[test]
    fn the_three_new_agents_start_with_their_prompt() {
        assert_eq!(start_arguments(Provider::Devin, "go"), vec!["--", "go"]);
        assert_eq!(start_arguments(Provider::Pi, "go"), vec!["go"]);
        assert_eq!(start_arguments(Provider::Vibe, " "), Vec::<String>::new());
        assert_eq!(command_name(Provider::Vibe), Some("vibe"));
        assert_eq!(name(Provider::Vibe, "file_system.search_replace"), "Edit");
        assert_eq!(
            name(Provider::Devin, "mcp__github__create_issue"),
            "github__create_issue"
        );
        assert_eq!(Provider::from_key("devin"), Some(Provider::Devin));
    }

    fn antigravity(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "conversationId": "a1",
            "workspacePaths": ["/w/rocket"],
            "cwd": "/w/rocket",
            "transcriptPath": "/h/.gemini/antigravity-cli/brain/a1/.system_generated/logs/transcript_full.jsonl",
            "modelName": "gemini-3.8-flash-high",
            "lastUserInput": "run the tests",
        });
        for (key, value) in extra.as_object().unwrap() {
            event[key] = value.clone();
        }
        envelope("antigravity", hook, event)
    }

    #[test]
    fn an_antigravity_conversation_is_told_by_its_hooks() {
        let mut t = Tracker::default();
        let decoded = decode(&antigravity("PreInvocation", json!({})), NOW, ON).unwrap();
        assert_eq!(decoded.provider, Some(Provider::Antigravity));
        assert!(
            decoded
                .transcript
                .unwrap()
                .ends_with("logs/transcript_full.jsonl")
        );
        feed(
            &mut t,
            &antigravity("PreInvocation", json!({ "invocationNum": 0 })),
            ON,
        );
        let (listed, _) = snap(&mut t, NOW, true);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].id, "antigravity:a1");
        assert_eq!(listed[0].provider, Provider::Antigravity);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert_eq!(listed[0].model.as_deref(), Some("gemini-3.8-flash-high"));
        assert_eq!(listed[0].chat.len(), 1);
        assert_eq!(listed[0].chat[0].text, "run the tests");
        feed(
            &mut t,
            &antigravity("PreInvocation", json!({ "invocationNum": 1 })),
            ON,
        );
        assert_eq!(snap(&mut t, NOW, true).0[0].chat.len(), 1);
        feed(
            &mut t,
            &antigravity(
                "PreToolUse",
                json!({ "stepIdx": 4, "toolCall": { "name": "run_command",
                        "args": { "CommandLine": "npm test", "toolSummary": "Run tests" } } }),
            ),
            ON,
        );
        let (listed, _) = snap(&mut t, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        let tool = listed[0].current_tool.clone().unwrap();
        assert_eq!(tool.name, "Bash");
        assert_eq!(tool.summary.as_deref(), Some("npm test"));
        feed(
            &mut t,
            &antigravity("PostToolUse", json!({ "stepIdx": 4 })),
            ON,
        );
        feed(
            &mut t,
            &antigravity(
                "PreToolUse",
                json!({ "stepIdx": 5, "toolCall": { "name": "write_to_file",
                        "args": { "TargetFile": "/w/rocket/src/a.ts" } } }),
            ),
            ON,
        );
        feed(
            &mut t,
            &antigravity("PostToolUse", json!({ "stepIdx": 5, "error": "denied" })),
            ON,
        );
        let (listed, _) = snap(&mut t, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert_eq!(listed[0].timeline.len(), 2);
        assert!(listed[0].timeline[0].finished.is_some() && !listed[0].timeline[0].failed);
        assert_eq!(listed[0].timeline[1].name, "Write");
        assert!(listed[0].timeline[1].failed);
        feed(
            &mut t,
            &antigravity(
                "Stop",
                json!({ "terminationReason": "NO_TOOL_CALL", "fullyIdle": true, "error": "" }),
            ),
            ON,
        );
        let (listed, _) = snap(&mut t, NOW, true);
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert!(listed[0].permission.is_none());
        assert!(!waits(&antigravity("PreToolUse", json!({}))));
        // The model picker's "auto" names no model; no conversation, no session.
        let auto = decode(
            &antigravity("PreInvocation", json!({ "modelName": "auto" })),
            NOW,
            ON,
        )
        .unwrap();
        assert!(!auto.events.iter().any(|e| matches!(e.kind, Kind::Model(_))));
        let none = decode(
            &envelope(
                "antigravity",
                "PreInvocation",
                json!({ "workspacePaths": ["/w"] }),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(none.events.is_empty());
        let hidden = decode(
            &antigravity("PreInvocation", json!({ "invocationNum": 0 })),
            NOW,
            OFF,
        )
        .unwrap();
        assert!(hidden.events.iter().any(|e| e.kind == Kind::Prompt(None)));
        let bare = decode(
            &envelope(
                "antigravity",
                "PreInvocation",
                json!({ "conversationId": "a3", "cwd": "/w/other" }),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert_eq!(bare.events[0].cwd.as_deref(), Some("/w/other"));
        // Without previews a command line is not kept.
        let quiet = decode(
            &antigravity(
                "PreToolUse",
                json!({ "stepIdx": 1, "toolCall": { "name": "run_command", "args": { "CommandLine": "rm -rf x" } } }),
            ),
            NOW,
            OFF,
        )
        .unwrap();
        assert!(
            quiet
                .events
                .iter()
                .any(|e| matches!(&e.kind, Kind::ToolStarted(u) if u.summary.is_none()))
        );
        // Its language server outlives the conversation: a quiet one leaves.
        t.prune(NOW + 60.0, |_| true);
        assert_eq!(snap(&mut t, NOW, true).0.len(), 1);
        t.prune(NOW + QUIET_FOR + 1.0, |_| true);
        assert!(snap(&mut t, NOW, true).0.is_empty());
    }

    #[test]
    fn antigravity_hooks_go_beside_the_persons_own_and_come_out_alone() {
        let exe = Path::new("/opt/Openbar/openbar");
        let own = json!({
            "lint-checker": { "PostToolUse": [{ "matcher": "run_command", "hooks": [{ "type": "command", "command": "./lint.sh" }] }] },
            "safety-gate": { "enabled": false, "PreToolUse": [{ "matcher": "run_command", "hooks": [{ "command": "./safety.sh" }] }] },
        });
        let installed = installer::antigravity_installing(&own, exe, "app");
        let mine = &installed[installer::own_name("app")];
        assert_eq!(installed["lint-checker"], own["lint-checker"]);
        assert_eq!(installed["safety-gate"], own["safety-gate"]);
        assert_eq!(
            mine.as_object().unwrap().len(),
            installer::ANTIGRAVITY_EVENTS.len()
        );
        assert_eq!(mine.pointer("/PreToolUse/0/matcher"), Some(&json!("*")));
        assert_eq!(mine.pointer("/Stop/0/type"), Some(&json!("command")));
        assert_eq!(installer::antigravity_removing(&installed, "app"), own);
        // Another app's hook stays when this one's goes.
        let both = installer::antigravity_installing(&installed, exe, "other");
        assert_eq!(
            installer::antigravity_removing(&both, "app")
                .as_object()
                .unwrap()
                .len(),
            3
        );
        let command = installer::antigravity_command("PreToolUse", exe, "app");
        if cfg!(windows) {
            assert!(
                command.starts_with(
                    "/opt/Openbar/openbar --hook --agent antigravity --event PreToolUse"
                )
            );
        } else {
            assert!(command.starts_with(
                "'/opt/Openbar/openbar' --hook --agent antigravity --event PreToolUse"
            ));
            let spaced =
                installer::antigravity_command("Stop", Path::new("/opt/My App/it's"), "app");
            assert!(spaced.starts_with(r"'/opt/My App/it'\''s' --hook"));
        }
        assert!(command.contains(&crate::hooks::installer::marker("app")));
        // State, from a file on disk.
        let home = std::env::temp_dir().join(format!("ob-ag-{}", rand_id()));
        let path = installer::antigravity_hooks(&home);
        assert!(path.ends_with(".gemini/config/hooks.json"));
        assert_eq!(
            installer::state(Provider::Antigravity, &home, exe, "", "app"),
            installer::State::Missing
        );
        installer::install(Provider::Antigravity, &home, exe, "", "app").unwrap();
        assert_eq!(
            installer::state(Provider::Antigravity, &home, exe, "", "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::state(
                Provider::Antigravity,
                &home,
                Path::new("/elsewhere/openbar"),
                "",
                "app"
            ),
            installer::State::Outdated
        );
        installer::remove(Provider::Antigravity, &home, "app").unwrap();
        assert_eq!(
            installer::state(Provider::Antigravity, &home, exe, "", "app"),
            installer::State::Missing
        );
        std::fs::write(&path, "{ not json").unwrap();
        assert!(installer::install(Provider::Antigravity, &home, exe, "", "app").is_err());
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "{ not json");
        assert_eq!(
            installer::state(Provider::Antigravity, &home, exe, "", "app"),
            installer::State::Unreadable
        );
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn an_antigravity_transcript_gives_the_last_reply() {
        let folder = std::env::temp_dir().join(format!("ob-ag-log-{}", rand_id()));
        std::fs::create_dir_all(&folder).unwrap();
        let log = folder.join("transcript_full.jsonl");
        let lines = [
            r#"{"type":"USER_INPUT","status":"DONE","content":"<USER_REQUEST>\nlist the files\n</USER_REQUEST>"}"#,
            r#"{"type":"PLANNER_RESPONSE","status":"DONE","tool_calls":[{"name":"run_command"}]}"#,
            r#"{"type":"PLANNER_RESPONSE","status":"DONE","content":"The folder holds a.txt."}"#,
            "not json",
        ];
        std::fs::write(&log, lines.join("\n")).unwrap();
        assert_eq!(
            antigravity_last_reply(&log).as_deref(),
            Some("The folder holds a.txt.")
        );
        let other = folder.join("notes.jsonl");
        std::fs::write(&other, lines.join("\n")).unwrap();
        assert!(antigravity_last_reply(&other).is_none());
        assert!(antigravity_last_reply(&folder.join("gone/transcript.jsonl")).is_none());
        let _ = std::fs::remove_dir_all(&folder);
    }

    #[test]
    #[cfg(target_os = "linux")]
    fn antigravitys_linux_package_is_known_by_its_program() {
        let apps = installer::antigravity_apps(Path::new("/home/me"));
        for program in [
            "/opt/Antigravity/antigravity-app",
            "/opt/Antigravity IDE/antigravity-ide",
            "/opt/antigravity-ide/antigravity-ide",
        ] {
            assert!(apps.iter().any(|p| p == Path::new(program)), "{program}");
        }
    }

    #[test]
    fn antigravity_is_named_and_started_with_its_prompt() {
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Antigravity));
        assert!(!Provider::Antigravity.answers_permissions());
        assert_eq!(
            Provider::from_key("antigravity"),
            Some(Provider::Antigravity)
        );
        assert_eq!(command_name(Provider::Antigravity), Some("agy"));
        assert_eq!(start_arguments(Provider::Antigravity, "go"), ["-i", "go"]);
        assert_eq!(name(Provider::Antigravity, "view_file"), "Read");
        // The file tools' names and argument since app 2.39 / IDE 2.10 / agy 1.5.27.
        assert_eq!(name(Provider::Antigravity, "read_file"), "Read");
        assert_eq!(name(Provider::Antigravity, "write_file"), "Write");
        assert_eq!(name(Provider::Antigravity, "edit_file"), "Edit");
        let renamed = antigravity_input(
            json!({ "Path": "/w/src/main.rs", "Target": "a" })
                .as_object()
                .unwrap(),
        );
        assert_eq!(renamed["file_path"], json!("/w/src/main.rs"));
        let kept = antigravity_input(
            json!({ "Path": "/a/x.rs", "AbsolutePath": "/b/y.rs" })
                .as_object()
                .unwrap(),
        );
        assert_eq!(kept["file_path"], json!("/b/y.rs"));
        assert_eq!(name(Provider::Grok, "edit_file"), "Edit_file");
        let late = decode(
            &envelope(
                "antigravity",
                "PostToolUse",
                json!({ "conversationId": "a1", "stepIdx": 9,
                      "toolCall": { "name": "manage_task", "args": {} } }),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(
            matches!(&late.events[0].kind, Kind::ToolFinished { name, .. } if name == "BashOutput")
        );
        assert_eq!(
            name(Provider::Antigravity, "browser_click"),
            "Browser_click"
        );
        assert_eq!(
            crate::hooks::transport::fixed_answer("antigravity", "PreToolUse"),
            Some(r#"{"decision":"ask"}"#)
        );
        assert_eq!(
            crate::hooks::transport::fixed_answer("antigravity", "Stop"),
            Some("{}")
        );
        assert_eq!(
            crate::hooks::transport::fixed_answer("gemini", "BeforeTool"),
            None
        );
    }

    #[test]
    fn a_checkout_says_its_branch_detached_head_or_nothing() {
        let root = std::env::temp_dir().join(format!("vs-head-{:x}", rand_id()));
        let repo = root.join("repo");
        std::fs::create_dir_all(repo.join(".git").join("worktrees").join("wt")).unwrap();
        let head = repo.join(".git").join("HEAD");
        std::fs::write(&head, "ref: refs/heads/main\n").unwrap();
        let folder = repo.to_string_lossy().into_owned();
        assert_eq!(read_head(&folder), Head::Branch("main".into()));
        // A checkout inside the session shows on the next read.
        std::fs::write(&head, "ref: refs/heads/feat/y\n").unwrap();
        assert_eq!(read_head(&folder), Head::Branch("feat/y".into()));
        std::fs::write(&head, "3f2c1a9e8d7b6c5a4f3e2d1c0b9a8f7e6d5c4b3a\n").unwrap();
        assert_eq!(read_head(&folder), Head::Detached);
        // A linked worktree reads its own HEAD through its .git file.
        let wt = root.join("wt");
        std::fs::create_dir_all(&wt).unwrap();
        let gitdir = repo.join(".git").join("worktrees").join("wt");
        std::fs::write(wt.join(".git"), format!("gitdir: {}\n", gitdir.display())).unwrap();
        std::fs::write(gitdir.join("HEAD"), "ref: refs/heads/worktree-wt\n").unwrap();
        assert_eq!(
            read_head(&wt.to_string_lossy()),
            Head::Branch("worktree-wt".into())
        );
        assert_eq!(read_head(""), Head::Unknown);
        assert_eq!(
            read_head(&root.join("nowhere").to_string_lossy()),
            Head::Unknown
        );
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn a_session_keeps_its_branch_only_where_head_cant_be_read() {
        let said = Some("feat/a".to_string());
        assert_eq!(
            live_branch(said.clone(), &Head::Branch("feat/b".into())).as_deref(),
            Some("feat/b")
        );
        assert_eq!(live_branch(said.clone(), &Head::Detached), None);
        assert_eq!(live_branch(said, &Head::Unknown).as_deref(), Some("feat/a"));
    }

    #[test]
    fn a_folder_reads_its_branch() {
        let root = std::env::temp_dir().join(format!("vs-branch-{:x}", rand_id()));
        let nested = root.join("repo").join("src");
        std::fs::create_dir_all(&nested).unwrap();
        std::fs::create_dir_all(root.join("repo").join(".git")).unwrap();
        std::fs::write(
            root.join("repo").join(".git").join("HEAD"),
            "ref: refs/heads/feat/x\n",
        )
        .unwrap();
        assert_eq!(
            read_branch(&nested.to_string_lossy()).as_deref(),
            Some("feat/x")
        );
        let _ = std::fs::remove_dir_all(&root);
    }

    // MARK: Vibe's app-server proxy (#251)

    const VIBE_SESSION: &str = "6267026e-5700-b9cb-3d47-f84eb25621f1";
    // As Vibe 3.1.2 sent it (trimmed of what the proxy does not read).
    const VIBE_APPROVAL: &str = r#"{"jsonrpc":"2.0","id":1,"method":"callback/call","params":{"callback":{"id":"approval-call_1-da12e44f","sessionId":"6267026e-5700-b9cb-3d47-f84eb25621f1","turnId":"turn-aee2","type":"callback","callbackId":"approval-call_1-da12e44f","title":"Approve file_system.bash","detail":{"kind":"approval","effect":{"toolName":"file_system.bash","display":{"summary":"bash: touch approved.txt","message":"touch approved.txt"},"kind":"shell","input":{"command":"touch approved.txt"}},"choices":["approve","approve_for_session","approve_permanently","deny","cancel_turn"],"pathScopeChoices":[],"reason":null},"state":{"status":"open"}}}}"#;
    const VIBE_QUESTION: &str = r#"{"jsonrpc":"2.0","id":2,"method":"callback/call","params":{"callback":{"id":"user-input-call_q-716120f1","sessionId":"30f956f5","type":"callback","callbackId":"user-input-call_q-716120f1","title":"Question","detail":{"kind":"user_input","request":{"questions":[{"question":"Which color?","header":"Color","options":[{"label":"Red","description":"warm"},{"label":"Blue","description":"cool"}],"multiSelect":false,"hideOther":false}],"footerNote":null}},"state":{"status":"open"}}}}"#;

    fn proxy_message(event: Value) -> Vec<u8> {
        super::super::vibe_proxy::envelope(&event, 4242)
    }

    #[test]
    fn a_proxy_approval_is_held_and_answered_here() {
        use super::super::vibe_proxy as proxy;
        let callback = proxy::callback_in_server_line(VIBE_APPROVAL.as_bytes()).unwrap();
        let sent = proxy::envelope(&proxy::event_for(&callback), 4242);
        assert!(is_envelope(&sent) && waits(&sent));
        let decoded = decode(&sent, NOW, ON).unwrap();
        assert!(decoded.from_proxy);
        assert_eq!(
            decoded.permission,
            Some((
                VIBE_SESSION.to_owned(),
                "approval-call_1-da12e44f".to_owned()
            ))
        );
        let Kind::HeldPermission(permission) = &decoded.events[0].kind else {
            panic!(
                "an approval is a request the island holds: {:?}",
                decoded.events
            )
        };
        assert_eq!(permission.tool, "Bash");
        assert_eq!(permission.detail, "touch approved.txt");
        assert!(permission.offers_always);
        assert_eq!(permission.request_id, "approval-call_1-da12e44f");
        assert!(permission.content.is_some());
        assert_eq!(
            decoded.events[0].pid, 0,
            "the proxy's pid is not the agent's"
        );

        let mut t = Tracker::default();
        feed(
            &mut t,
            &envelope(
                "vibe",
                "session_start",
                json!({ "hook_event_name": "session_start", "session_id": VIBE_SESSION, "cwd": "C:/w/vibe-app", "model": "devstral" }),
            ),
            ON,
        );
        feed(&mut t, &sent, ON);
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        assert_eq!(
            listed[0].permission.as_ref().map(|p| p.tool.as_str()),
            Some("Bash")
        );
        assert_eq!(
            listed[0].waiting_for, None,
            "answered here, not in the terminal"
        );
        assert_eq!(listed[0].cwd, "C:/w/vibe-app");
        // Answered in the terminal, the card goes.
        feed(
            &mut t,
            &proxy_message(
                json!({ "kind": "settled", "session": VIBE_SESSION, "request": "approval-call_1-da12e44f" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert!(listed[0].permission.is_none());
        assert_ne!(listed[0].phase, SessionPhase::WaitingPermission);
    }

    #[test]
    fn a_session_started_by_hand_is_still_answered_in_the_terminal() {
        let mut t = Tracker::default();
        feed(
            &mut t,
            &envelope(
                "vibe",
                "notification",
                json!({ "hook_event_name": "notification", "session_id": "hand", "cwd": "C:/w/x",
                        "notification_type": "approval_requested", "tool_name": "file_system.bash",
                        "message": "Vibe needs your approval" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert!(listed[0].permission.is_none());
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        assert!(!waits(&envelope(
            "vibe",
            "notification",
            json!({ "notification_type": "approval_requested", "session_id": "hand" })
        )));
    }

    #[test]
    fn a_proxy_question_is_asked_like_claude_codes() {
        use super::super::vibe_proxy as proxy;
        let callback = proxy::callback_in_server_line(VIBE_QUESTION.as_bytes()).unwrap();
        let sent = proxy::envelope(&proxy::event_for(&callback), 4242);
        assert!(waits(&sent));
        let decoded = decode(&sent, NOW, ON).unwrap();
        let Kind::HeldPermission(permission) = &decoded.events[0].kind else {
            panic!("a question is a request the island holds")
        };
        assert!(permission.asks_questions());
        assert_eq!(permission.tool, Question::TOOL);
        assert_eq!(permission.questions[0].question, "Which color?");
        assert_eq!(
            permission.questions[0]
                .options
                .iter()
                .map(|o| o.label.as_str())
                .collect::<Vec<_>>(),
            ["Red", "Blue"]
        );
        assert_eq!(
            permission.questions[0].options[0].description.as_deref(),
            Some("warm")
        );
        let reply = |d, q: &[Question]| -> Value {
            serde_json::from_slice(&vibe_reply(&d, q).unwrap()).unwrap()
        };
        use super::super::hook_message::Decision;
        let picked = reply(
            Decision::Answer([("Which color?".to_owned(), vec!["Blue".to_owned()])].into()),
            &permission.questions,
        );
        assert_eq!(picked["answers"][0]["answer"], "Blue");
        assert_eq!(picked["answers"][0]["isOther"], false);
        let typed = reply(
            Decision::Answer([("Which color?".to_owned(), vec!["green".to_owned()])].into()),
            &permission.questions,
        );
        assert_eq!(typed["answers"][0]["isOther"], true);
        assert_eq!(
            reply(Decision::Deny, &permission.questions)["cancelled"],
            true
        );
        assert!(
            vibe_reply(
                &Decision::Answer([("Other?".to_owned(), vec!["x".to_owned()])].into()),
                &permission.questions
            )
            .is_none()
        );
        assert!(vibe_reply(&Decision::Answer(Default::default()), &permission.questions).is_none());
    }

    #[test]
    fn what_the_island_answers_to_an_approval_is_vibes_own_decisions() {
        use super::super::hook_message::{DENY_MESSAGE, Decision};
        let reply = |d: Decision| -> Value {
            serde_json::from_slice(&vibe_reply(&d, &[]).unwrap()).unwrap()
        };
        assert_eq!(reply(Decision::Allow)["decision"], "approve");
        assert_eq!(
            reply(Decision::AllowAlways)["decision"],
            "approve_for_session"
        );
        assert_eq!(reply(Decision::Deny)["decision"], "deny");
        assert_eq!(reply(Decision::Deny)["feedback"], DENY_MESSAGE);
    }

    #[test]
    fn the_proxy_tells_of_a_session_and_of_one_answered_elsewhere() {
        let attach =
            proxy_message(json!({ "kind": "attach", "session": VIBE_SESSION, "cwd": "C:/w/app" }));
        let decoded = decode(&attach, NOW, ON).unwrap();
        assert!(!waits(&attach));
        assert_eq!(decoded.attached.as_deref(), Some(VIBE_SESSION));
        assert!(decoded.events.is_empty());
        let settled =
            proxy_message(json!({ "kind": "settled", "session": VIBE_SESSION, "request": "r1" }));
        assert!(!waits(&settled));
        assert_eq!(
            decode(&settled, NOW, ON).unwrap().events[0].kind,
            Kind::PermissionSettled(Some("r1".to_owned()))
        );
        // Vibe's hooks are not the proxy.
        let hook = envelope(
            "vibe",
            "notification",
            json!({ "session_id": "v1", "notification_type": "turn_completed" }),
        );
        assert!(!decode(&hook, NOW, ON).unwrap().from_proxy);
        // A proxy message with nothing to say is read without a crash.
        assert!(
            decode(&proxy_message(json!({ "kind": "approval" })), NOW, ON)
                .unwrap()
                .events
                .is_empty()
        );
        assert!(
            decode(
                &proxy_message(
                    json!({ "kind": "question", "session": "s", "request": "r", "questions": [] })
                ),
                NOW,
                ON
            )
            .unwrap()
            .events
            .is_empty()
        );
    }

    /// Gemini CLI and Cursor run a hook with `bash -c` (or `sh -c`) on Linux,
    /// where PowerShell's `& "…"` is a syntax error: the hook must be one a
    /// POSIX shell runs, the path quoted, quotes in it and all (#236).
    #[cfg(not(windows))]
    #[test]
    fn a_hook_command_runs_in_a_posix_shell() {
        let folder = std::env::temp_dir().join(format!("ob236 it's-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&folder);
        std::fs::create_dir_all(&folder).unwrap();
        let exe = folder.join("open bar");
        let out = folder.join("args.txt");
        std::fs::write(&exe, "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$OB236_OUT\"\n").unwrap();
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(&exe, std::fs::Permissions::from_mode(0o755)).unwrap();
        }
        for (provider, event) in [
            (Provider::Gemini, "BeforeTool"),
            (Provider::Cursor, "beforeSubmitPrompt"),
        ] {
            let command = installer::command(provider, event, &exe, "app");
            assert!(command.starts_with('\''), "{command}");
            let status = std::process::Command::new("sh")
                .arg("-c")
                .arg(&command)
                .env("OB236_OUT", &out)
                .status()
                .unwrap();
            assert!(status.success(), "{command}");
            let args = std::fs::read_to_string(&out).unwrap();
            let mut wanted = vec!["--hook", "--agent", provider.key(), "--event", event];
            if provider == Provider::Cursor {
                wanted.push("--continue");
            }
            wanted.extend(["--marker", "openbar-hook", "--app", "app"]);
            assert_eq!(args.lines().collect::<Vec<_>>(), wanted);
        }
        // A tool's hook names the tool, and only with a tag the island makes.
        let command =
            installer::portable_command_via(Provider::Custom, "Stop", &exe, "app", Some("x y"));
        assert!(!command.contains("--via"));
        let command = installer::command_via(Provider::Codex, "Stop", &exe, "app", Some("a1b2c3"));
        assert!(command.contains("--event Stop --via a1b2c3 --marker"));
        let _ = std::fs::remove_dir_all(&folder);
    }

    /// Codex heard through a second home's hooks is a session of its own,
    /// apart from Codex's server, answered in Codex's terminal (#236).
    #[test]
    fn codex_through_hooks_is_a_session_of_its_own() {
        let payload = json!({ "session_id": "t1", "turn_id": "u1", "cwd": "/w/app",
            "hook_event_name": "PermissionRequest", "model": "gpt-5-codex",
            "permission_mode": "default", "tool_name": "Bash",
            "tool_input": { "command": "rm -rf build" }, "transcript_path": null });
        let data = serde_json::to_vec(&json!({ "openbar": "codex", "hook": "PermissionRequest",
            "pid": 9, "via": "a1b2c3d4e5f6", "event": payload }))
        .unwrap();
        let decoded = decode(&data, NOW, ON).unwrap();
        assert_eq!(decoded.provider, Some(Provider::Codex));
        assert_eq!(decoded.events[0].id(), "codex:a1b2c3d4e5f6:t1");
        assert!(decoded.permission.is_none());
        // A Codex envelope that names no folder, or a bad one, is not taken.
        let unnamed = envelope("codex", "Stop", payload.clone());
        assert!(decode(&unnamed, NOW, ON).is_none());
        let bad = serde_json::to_vec(&json!({ "openbar": "codex", "hook": "Stop",
            "via": "../x", "event": payload }))
        .unwrap();
        assert!(decode(&bad, NOW, ON).is_none());
        let mut tracker = Tracker::default();
        for event in decoded.events {
            tracker.ingest(event, NOW);
        }
        let (listed, _) = snap(&mut tracker, NOW, true);
        let session = &listed[0];
        assert_eq!(session.provider, Provider::Codex);
        assert_eq!(session.via.as_deref(), Some("a1b2c3d4e5f6"));
        assert!(!session.codex_server());
        assert!(session.permission.is_none());
        assert_eq!(session.waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
        assert_eq!(session.model.as_deref(), Some("gpt-5-codex"));
        // A failed tool and the last reply are heard as Claude Code's are.
        let stop = serde_json::to_vec(
            &json!({ "openbar": "codex", "hook": "Stop", "via": "a1b2c3d4e5f6",
            "event": { "session_id": "t1", "last_assistant_message": "All done." } }),
        )
        .unwrap();
        let events = decode(&stop, NOW, ON).unwrap().events;
        assert!(
            matches!(&events[0].kind, Kind::Stopped { last_text: Some(t), .. } if t == "All done.")
        );
        let failed = serde_json::to_vec(&json!({ "openbar": "custom", "hook": "PostToolUseFailure",
            "via": "tool-1", "event": { "session_id": "k", "tool_name": "Bash", "tool_input": {} } }))
        .unwrap();
        let events = decode(&failed, NOW, ON).unwrap().events;
        assert!(matches!(
            &events[0].kind,
            Kind::ToolFinished { failed: true, .. }
        ));
        assert_eq!(
            installer::devin_config(Path::new("/h"))
                .file_name()
                .unwrap(),
            "config.json"
        );
    }

    /// An agent heard through hooks hands off its turn as Claude Code does:
    /// its Edit and Bash calls, mapped from its own names (#404).
    #[test]
    fn a_hook_agents_finished_turn_hands_off_its_edits_and_checks() {
        let mut tracker = Tracker::default();
        let gemini = |hook: &str, extra: Value| {
            let mut event = json!({ "session_id": "g1", "cwd": "C:/w/app" });
            event
                .as_object_mut()
                .unwrap()
                .extend(extra.as_object().unwrap().clone());
            envelope("gemini", hook, event)
        };
        let edit = json!({ "tool_name": "replace", "tool_input":
            { "file_path": "C:/w/app/src/main.py", "old_string": "a", "new_string": "b\nc" } });
        let test =
            json!({ "tool_name": "run_shell_command", "tool_input": { "command": "pytest -q" } });
        feed(
            &mut tracker,
            &gemini("BeforeAgent", json!({ "prompt": "fix it" })),
            ON,
        );
        feed(&mut tracker, &gemini("BeforeTool", edit.clone()), ON);
        feed(&mut tracker, &gemini("AfterTool", edit), ON);
        feed(&mut tracker, &gemini("BeforeTool", test.clone()), ON);
        let mut failed = test;
        failed["tool_response"] = json!({ "error": "1 failed" });
        feed(&mut tracker, &gemini("AfterTool", failed), ON);
        assert!(
            snap(&mut tracker, NOW, true).0[0].handoff.is_none(),
            "none while the turn runs"
        );
        feed(
            &mut tracker,
            &gemini(
                "AfterAgent",
                json!({ "prompt_response": "Fixed. It is not yet tested on Windows." }),
            ),
            ON,
        );
        let handoff = snap(&mut tracker, NOW, true).0[0].handoff.clone().unwrap();
        let json = serde_json::to_value(&handoff).unwrap();
        assert_eq!(
            json["changed"],
            json!([{ "path": "src/main.py", "added": 2, "removed": 1 }])
        );
        assert_eq!(
            json["checks"],
            json!([{ "kind": "test", "label": "pytest -q", "outcome": "failed" }])
        );
        assert_eq!(
            json["open"],
            json!([
                { "source": "check", "text": "pytest -q" },
                { "source": "reply", "text": "It is not yet tested on Windows." },
            ])
        );
        // Previews off: no path, command or text, here or in memory.
        tracker.purge_content();
        let text = serde_json::to_string(&snap(&mut tracker, NOW, false).0[0].handoff).unwrap();
        assert!(
            !text.contains("main.py") && !text.contains("pytest"),
            "{text}"
        );
    }

    /// A turn that stops before a tool says it ended: the file it was
    /// writing is not counted, and its check went nowhere anyone can tell
    /// (#404).
    #[test]
    fn a_tool_the_turn_stopped_first_counts_for_nothing() {
        let mut tracker = Tracker::default();
        let event = |kind| AgentEvent {
            provider: Provider::Gemini,
            session_id: "g1".into(),
            pid: 0,
            cwd: Some("/w/app".into()),
            date: NOW,
            kind,
        };
        let write = json!({ "file_path": "/w/app/a.ts", "content": "a\nb\n" });
        let test = json!({ "command": "npm test" });
        tracker.ingest(event(Kind::Prompt(None)), NOW);
        for (name, input) in [("Write", &write), ("Bash", &test)] {
            let tool = tool_use(name, input.as_object().unwrap(), NOW, ON);
            tracker.ingest(event(Kind::ToolStarted(tool)), NOW);
        }
        tracker.ingest(
            event(Kind::Stopped {
                last_text: None,
                failed: false,
            }),
            NOW,
        );
        let handoff = snap(&mut tracker, NOW, true).0[0].handoff.clone().unwrap();
        assert_eq!((handoff.changed_count, handoff.added), (0, 0));
        assert_eq!(
            handoff.checks[0].outcome,
            crate::sessions::handoff::Outcome::Unknown
        );
        assert_eq!(handoff.open_count, 0);
    }

    /// Aider never says a command failed: its checks end unknown (#404).
    #[test]
    fn aiders_checks_end_unknown() {
        let mut tracker = Tracker::default();
        let event = |kind| AgentEvent {
            provider: Provider::Aider,
            session_id: "a1".into(),
            pid: 0,
            cwd: Some("/w/app".into()),
            date: NOW,
            kind,
        };
        let input = json!({ "command": "pytest" });
        let tool = tool_use("Bash", input.as_object().unwrap(), NOW, ON);
        tracker.ingest(event(Kind::Prompt(None)), NOW);
        tracker.ingest(event(Kind::ToolStarted(tool.clone())), NOW);
        tracker.ingest(
            event(Kind::ToolFinished {
                id: Some(tool.id.clone()),
                name: tool.name.clone(),
                input_key: tool.input_key,
                failed: false,
                started: Some(NOW),
            }),
            NOW,
        );
        tracker.ingest(
            event(Kind::Stopped {
                last_text: None,
                failed: false,
            }),
            NOW,
        );
        let handoff = snap(&mut tracker, NOW, true).0[0].handoff.clone().unwrap();
        assert_eq!(handoff.checks.len(), 1);
        assert_eq!(
            handoff.checks[0].outcome,
            crate::sessions::handoff::Outcome::Unknown
        );
        assert_eq!(handoff.open_count, 0);
    }

    // MARK: Grok CLI (#243)

    /// The fields every hook of grok 1.0.89 sent in a live run (macOS, 2026-11-18).
    fn grok(hook: &str, event: &str, extra: Value) -> Vec<u8> {
        let mut json = json!({
            "hookEventName": event, "sessionId": "01a1ef72", "session_id": "01a1ef72",
            "cwd": "C:/w/rocket", "workspaceRoot": "C:/w/rocket", "permissionMode": "default",
            "transcriptPath": "C:/h/.grok/sessions/C%3A%2Fw%2Frocket/01a1ef72/updates.jsonl",
        });
        for (key, value) in extra.as_object().unwrap() {
            json[key] = value.clone();
        }
        envelope("grok", hook, json)
    }

    fn shell() -> Value {
        json!({ "toolName": "run_terminal_command", "toolUseId": "call_1",
                "toolInput": { "command": "rm -rf build", "description": "Clean the build" } })
    }

    #[test]
    fn a_grok_session_is_told_by_its_hooks() {
        let decoded = decode(&grok("Stop", "stop", json!({})), NOW, ON).unwrap();
        assert_eq!(decoded.provider, Some(Provider::Grok));
        assert!(
            decoded
                .transcript
                .unwrap()
                .ends_with("/01a1ef72/updates.jsonl")
        );
        let mut t = Tracker::default();
        feed(
            &mut t,
            &grok(
                "SessionStart",
                "session_start",
                json!({ "modelId": "grok-4.5" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].id, "grok:01a1ef72");
        assert_eq!(listed[0].provider, Provider::Grok);
        assert_eq!(listed[0].phase, SessionPhase::Idle);
        assert_eq!(listed[0].model.as_deref(), Some("grok-4.5"));
        feed(
            &mut t,
            &grok(
                "UserPromptSubmit",
                "user_prompt_submit",
                json!({ "prompt": "clean up" }),
            ),
            ON,
        );
        feed(&mut t, &grok("PreToolUse", "pre_tool_use", shell()), ON);
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(listed[0].current_tool.as_ref().unwrap().name, "Bash");
        feed(&mut t, &grok("PostToolUse", "post_tool_use", shell()), ON);
        feed(
            &mut t,
            &grok(
                "Stop",
                "stop",
                json!({ "reason": "end_turn", "lastAssistantMessage": "Cleaned." }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("Cleaned."));
        // As Grok shuts down it runs Stop once more, beside SessionEnd.
        let shutdown = decode(
            &grok("Stop", "stop", json!({ "reason": "shutdown" })),
            NOW,
            ON,
        )
        .unwrap();
        assert!(shutdown.events.is_empty());
        feed(
            &mut t,
            &grok("SessionEnd", "session_end", json!({ "reason": "shutdown" })),
            ON,
        );
        assert!(snap(&mut t, NOW, true).0.is_empty());
        // Interrupted or refused: the turn ends with no done.
        feed(
            &mut t,
            &grok("UserPromptSubmit", "user_prompt_submit", json!({})),
            ON,
        );
        feed(
            &mut t,
            &grok(
                "StopCancelled",
                "stop_cancelled",
                json!({ "reason": "user_interrupt" }),
            ),
            ON,
        );
        assert_eq!(snap(&mut t, NOW, true).0[0].phase, SessionPhase::Idle);
    }

    /// A Grok turn that ended with this hook.
    fn grok_turn(t: &mut Tracker, hook: &str, event: &str, extra: Value) {
        feed(
            t,
            &grok("UserPromptSubmit", "user_prompt_submit", json!({})),
            ON,
        );
        feed(t, &grok(hook, event, extra), ON);
    }

    #[test]
    fn a_failed_grok_turn_says_so_and_a_cancelled_one_does_not() {
        let mut t = Tracker::default();
        grok_turn(
            &mut t,
            "StopFailure",
            "stop_failure",
            json!({ "error": "server_error" }),
        );
        let row = &snap(&mut t, NOW, true).0[0];
        assert_eq!(row.phase, SessionPhase::Idle);
        assert_eq!(row.failed_at, Some(NOW));
        assert!(!row.turn_completed && row.limit_stop.is_none());
        assert!(!t.awaits_grok_limit(NOW), "only a rate limit is looked up");
        // The next prompt leaves it behind.
        grok_turn(
            &mut t,
            "StopCancelled",
            "stop_cancelled",
            json!({ "reason": "user_interrupt", "error": "rate_limit" }),
        );
        assert_eq!(snap(&mut t, NOW, true).0[0].failed_at, None);
        assert!(!t.awaits_grok_limit(NOW));
    }

    #[test]
    fn a_rate_limited_grok_turn_waits_for_its_plan_only_once_it_is_spent() {
        let mut t = Tracker::default();
        let limited = json!({ "error": "rate_limit" });
        grok_turn(&mut t, "StopFailure", "stop_failure", limited.clone());
        assert!(t.awaits_grok_limit(NOW));
        // A window that renewed before the turn failed did not stop it.
        let before = NOW - 60.0;
        t.grok_plan_read(Some((before, Some(NOW - 1.0))), NOW);
        assert!(t.awaits_grok_limit(NOW));
        // Nor did one spent long after it.
        t.grok_plan_read(Some((before, Some(NOW + 9_000.0))), NOW + 3_600.0);
        assert!(!t.awaits_grok_limit(NOW + 3_600.0) && t.awaits_grok_limit(NOW));
        t.grok_plan_read(Some((before, Some(NOW + 600.0))), NOW);
        assert!(!t.awaits_grok_limit(NOW));
        let row = &snap(&mut t, NOW, true).0[0];
        assert_eq!(row.phase, SessionPhase::Limited);
        assert_eq!(row.limit_stop.and_then(|s| s.resets_at), Some(NOW + 600.0));
        // It lifts at the reset, and at once when a turn begins.
        assert_eq!(
            snap(&mut t, NOW + 601.0, true).0[0].phase,
            SessionPhase::Idle
        );
        feed(
            &mut t,
            &grok("UserPromptSubmit", "user_prompt_submit", json!({})),
            ON,
        );
        let row = &snap(&mut t, NOW, true).0[0];
        assert_eq!(row.phase, SessionPhase::Generating);
        assert!(row.limit_stop.is_none() && row.failed_at.is_none());
    }

    #[test]
    fn a_rate_limited_grok_turns_end_is_told_once_as_what_it_was() {
        let limited = || {
            let mut t = Tracker::default();
            grok_turn(
                &mut t,
                "StopFailure",
                "stop_failure",
                json!({ "error": "rate_limit" }),
            );
            t
        };
        let row = |t: &mut Tracker, at: Time| snap(t, at, true).0.remove(0);
        // Whether the plan is spent is being asked: the turn is not over yet.
        let mut t = limited();
        t.grok_plan_read(Some((NOW - 60.0, None)), NOW);
        let held = row(&mut t, NOW + 1.0);
        assert!(held.phase.is_working(), "{:?}", held.phase);
        assert!(held.failed_at.is_none() && held.turn_ended_at.is_none());
        t.grok_plan_read(Some((NOW + 2.0, Some(NOW + 600.0))), NOW + 2.0);
        assert_eq!(row(&mut t, NOW + 2.0).phase, SessionPhase::Limited);
        // Room in a plan read since: the server was busy.
        let mut t = limited();
        t.grok_plan_read(Some((NOW + 2.0, None)), NOW + 2.0);
        let failed = row(&mut t, NOW + 2.0);
        assert_eq!(failed.phase, SessionPhase::Idle);
        assert_eq!(failed.failed_at, Some(NOW));
        // A reading that comes to say otherwise still counts.
        t.grok_plan_read(Some((NOW + 60.0, Some(NOW + 600.0))), NOW + 60.0);
        assert_eq!(row(&mut t, NOW + 60.0).phase, SessionPhase::Limited);
        // No reading at all, or none in time: it failed.
        let mut t = limited();
        t.grok_plan_read(None, NOW);
        assert_eq!(row(&mut t, NOW).failed_at, Some(NOW));
        let mut t = limited();
        assert!(row(&mut t, NOW + 19.0).failed_at.is_none());
        assert_eq!(row(&mut t, NOW + 21.0).failed_at, Some(NOW));
        // The next turn that fails waits for a reading of its own.
        let mut t = limited();
        t.grok_plan_read(Some((NOW + 1.0, None)), NOW + 1.0);
        grok_turn(
            &mut t,
            "StopFailure",
            "stop_failure",
            json!({ "error": "rate_limit" }),
        );
        assert!(row(&mut t, NOW).failed_at.is_none());
    }

    fn grok_question(extra: Value) -> Value {
        let mut json = json!({ "toolName": "ask_user_question", "toolUseId": "call_q",
            "toolInput": { "questions": [{ "question": "Which rounding?", "options": [
                { "label": "Per line", "description": "Each line" }, { "label": "Per cart" }] }] } });
        for (key, value) in extra.as_object().unwrap() {
            json[key] = value.clone();
        }
        json
    }

    #[test]
    fn a_grok_question_is_a_card_its_notice_leaves_alone() {
        let mut t = Tracker::default();
        let ask = grok("PreToolUse", "pre_tool_use", grok_question(json!({})));
        feed(&mut t, &ask, OFF);
        let shown = snap(&mut t, NOW, false).0.remove(0);
        assert_eq!(shown.phase, SessionPhase::WaitingPermission);
        let asked = shown.permission.unwrap();
        assert_eq!(asked.request_id, "call_q");
        assert_eq!(asked.questions[0].options.len(), 2);
        feed(
            &mut t,
            &grok(
                "Notification",
                "notification",
                json!({ "notificationType": "elicitation_dialog" }),
            ),
            OFF,
        );
        let still = snap(&mut t, NOW, false).0.remove(0);
        assert_eq!(still.permission.map(|p| p.questions.len()), Some(1));
        let done = grok("PostToolUse", "post_tool_use", grok_question(json!({})));
        feed(&mut t, &done, OFF);
        let after = snap(&mut t, NOW, false).0.remove(0);
        assert!(after.permission.is_none() && after.waiting_for.is_none());
        assert_eq!(after.phase, SessionPhase::Generating);
    }

    #[test]
    fn a_groks_to_do_list_effort_and_no_ask_mode_show() {
        let mut t = Tracker::default();
        let todos = |status: &str| {
            json!({ "toolName": "todo_write", "toolUseId": "call_t",
                "toolInput": { "merge": true, "todos": [{ "id": "2", "status": status }] },
                "toolResult": { "type": "Todo", "TodosUpdated": { "todos": [
                    { "content": "Read the cart", "status": "completed" },
                    { "content": "Round per line", "status": status }] } } })
        };
        let prompt = || grok("UserPromptSubmit", "user_prompt_submit", json!({}));
        let row = |t: &mut Tracker, previews: bool| snap(t, NOW, previews).0.remove(0);
        feed(&mut t, &prompt(), ON);
        feed(
            &mut t,
            &grok("PostToolUse", "post_tool_use", todos("in_progress")),
            ON,
        );
        let tasks = row(&mut t, true).tasks.unwrap();
        assert_eq!((tasks.done, tasks.total), (1, 2));
        assert_eq!(tasks.current.as_deref(), Some("Round per line"));
        let hidden = row(&mut t, false).tasks.unwrap();
        assert!(hidden.current.is_none() && hidden.items.is_empty());
        // One still open stays through the next prompt; a finished one goes with it.
        feed(&mut t, &prompt(), ON);
        assert!(row(&mut t, true).tasks.is_some());
        feed(
            &mut t,
            &grok("PostToolUse", "post_tool_use", todos("completed")),
            ON,
        );
        assert!(row(&mut t, true).tasks.unwrap().finished());
        feed(&mut t, &prompt(), ON);
        assert!(row(&mut t, true).tasks.is_none());

        assert!(!row(&mut t, true).auto_mode);
        let always = json!({ "permissionMode": "bypassPermissions" });
        feed(
            &mut t,
            &grok("UserPromptSubmit", "user_prompt_submit", always.clone()),
            ON,
        );
        assert!(row(&mut t, true).auto_mode);
        feed(&mut t, &prompt(), ON);
        assert!(!row(&mut t, true).auto_mode, "back to asking");
        let effort = AgentEvent {
            provider: Provider::Grok,
            session_id: "01a1ef72".into(),
            pid: 0,
            cwd: None,
            date: NOW,
            kind: Kind::Effort("xhigh".into()),
        };
        t.ingest(effort, NOW);
        assert_eq!(row(&mut t, true).effort.as_deref(), Some("xhigh"));
        // Its last hook brings no session back.
        let gone = decode(&grok("SessionEnd", "session_end", always), NOW, ON).unwrap();
        assert_eq!(gone.events.len(), 1);
        assert_eq!(gone.events[0].kind, Kind::Ended);
    }

    #[test]
    fn a_groks_effort_is_the_one_its_summary_keeps() {
        let effort = |json: Value| grok_effort_in(json.to_string().as_bytes());
        assert_eq!(
            effort(json!({ "reasoning_effort": "xhigh" })).as_deref(),
            Some("xhigh")
        );
        for none in [
            json!({}),
            json!({ "reasoning_effort": null }),
            json!({ "reasoning_effort": "--yolo x" }),
        ] {
            assert_eq!(effort(none), None);
        }
        assert_eq!(grok_effort_in(b"{"), None);
    }

    #[test]
    fn a_grok_title_is_the_one_its_resume_lists() {
        let title = |json: Value| grok_title_in(json.to_string().as_bytes());
        assert_eq!(
            title(json!({"generated_title": " Cart\n totals ", "session_summary": "x"})).as_deref(),
            Some("Cart totals")
        );
        assert_eq!(
            title(json!({"generated_title": "", "session_summary": "Fix it"})).as_deref(),
            Some("Fix it")
        );
        assert_eq!(title(json!({"generated_title": null})), None);
        assert_eq!(grok_title_in(b"{"), None);
    }

    #[test]
    fn grok_starts_with_the_model_and_effort_picked() {
        let start = |model, effort| grok_start_arguments(" -v fix ", model, effort, &[]);
        assert_eq!(start(None, None), ["--", "-v fix"]);
        assert_eq!(
            start(Some("grok-4.6"), Some("high")),
            [
                "--model=grok-4.6",
                "--reasoning-effort=high",
                "--",
                "-v fix"
            ]
        );
        assert_eq!(start(Some(""), Some("--yolo x")), ["--", "-v fix"]);
        assert_eq!(
            grok_start_arguments("", Some("grok-4.6"), None, &[]),
            ["--model=grok-4.6"]
        );
        let safe = ["Bash(git status:*)".to_owned(), "Bash(bun test:*)".into()];
        assert_eq!(
            grok_start_arguments("fix", None, Some("low"), &safe),
            [
                "--reasoning-effort=low",
                "--allow=Bash(git status:*)",
                "--allow=Bash(bun test:*)",
                "--",
                "fix"
            ]
        );
    }

    #[test]
    fn a_grok_prompt_waits_on_the_tool_named_before_it() {
        let mut t = Tracker::default();
        feed(&mut t, &grok("PreToolUse", "pre_tool_use", shell()), OFF);
        feed(
            &mut t,
            &grok(
                "Notification",
                "notification",
                json!({ "notificationType": "permission_prompt" }),
            ),
            OFF,
        );
        let listed = snap(&mut t, NOW, false).0;
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        let asked = listed[0].permission.clone().unwrap();
        assert_eq!(asked.tool, "Bash");
        assert_eq!(asked.detail, "rm -rf build");
        assert!(asked.content.as_ref().is_some_and(|c| c.complete));
        assert!(listed[0].waiting_for.is_none());
        // Where the terminal takes no keys, the person answers in Grok.
        let elsewhere = t
            .snapshot(
                NOW,
                OFF,
                |_| Place {
                    host: HostKind::Vscode,
                    takes_keys: false,
                    accepts_replies: true,
                    host_name: None,
                },
                |_| None,
            )
            .0;
        assert!(elsewhere[0].permission.is_none());
        assert_eq!(
            elsewhere[0].waiting_for.as_deref(),
            Some(ANSWER_IN_TERMINAL)
        );
        // Answered in Grok's own terminal: the tool runs, and the wait ends.
        feed(&mut t, &grok("PostToolUse", "post_tool_use", shell()), OFF);
        assert!(snap(&mut t, NOW, false).0[0].permission.is_none());
        // A cut command can't be allowed from the island (#224).
        let cut = grok_ask(
            "Bash",
            shell()["toolInput"].as_object().unwrap(),
            None,
            true,
            NOW,
        );
        assert!(!cut.content.unwrap().complete);
        // A question the island can't read waits in Grok.
        feed(
            &mut t,
            &grok(
                "PreToolUse",
                "pre_tool_use",
                json!({ "toolName": "ask_user_question" }),
            ),
            OFF,
        );
        let listed = snap(&mut t, NOW, false).0;
        assert_eq!(listed[0].phase, SessionPhase::WaitingInput);
        assert_eq!(listed[0].waiting_for.as_deref(), Some(ANSWER_IN_TERMINAL));
    }

    #[test]
    fn grok_hooks_are_a_file_of_the_islands_own() {
        let exe = Path::new("C:/Openbar/Openbar.exe");
        let file: Value = serde_json::from_slice(&installer::grok_file(exe, "app")).unwrap();
        let hooks = file["hooks"].as_object().unwrap();
        assert_eq!(hooks.len(), installer::GROK_EVENTS.len());
        let pre = &hooks["PreToolUse"][0];
        assert!(pre.get("matcher").is_none());
        assert_eq!(pre["hooks"][0]["timeout"], installer::EVENT_TIMEOUT);
        let command = pre["hooks"][0]["command"].as_str().unwrap();
        assert!(
            command.starts_with("C:/Openbar/Openbar.exe --hook --agent grok --event PreToolUse")
        );
        assert!(
            installer::grok_hooks(Path::new("/h"), "app").ends_with("hooks/openbar-app.json")
                || std::env::var_os("GROK_HOME").is_some()
        );
        assert_eq!(
            installer::file_in(Provider::Grok, Path::new("/g"), "app"),
            Some(Path::new("/g").join("hooks").join("openbar-app.json"))
        );
        assert!(installer::FOLDERS_BY_HAND.contains(&Provider::Grok));
        assert_eq!(command_name(Provider::Grok), Some("grok"));
        assert_eq!(start_arguments(Provider::Grok, "-go"), vec!["--", "-go"]);
        assert!(
            Provider::Grok.answers_permissions() && Provider::HOOK_AGENTS.contains(&Provider::Grok)
        );
    }

    #[test]
    fn grok_runs_claude_codes_hooks_with_its_own_input() {
        let grok_input = serde_json::to_vec(&json!({ "hookEventName": "user_prompt_submit",
            "sessionId": "s", "workspaceRoot": "C:/w", "prompt": "hi" }))
        .unwrap();
        let claude = serde_json::to_vec(&json!({ "hook_event_name": "UserPromptSubmit",
            "session_id": "s", "transcript_path": "C:/t.jsonl" }))
        .unwrap();
        assert!(is_grok_payload(&grok_input) && !is_grok_payload(&claude));
        assert_eq!(
            grok_model_in(br#"{"current_model_id":"grok-code-fast","session_summary":"hi"}"#)
                .as_deref(),
            Some("grok-code-fast")
        );
        assert_eq!(grok_model_in(br#"{"current_model_id":" "}"#), None);
        let active = br#"[{"session_id":"a","pid":11,"cwd":"C:/w"},{"session_id":"b","pid":22,"cwd":"C:/w"}]"#;
        assert_eq!(grok_session_pid_in(active, "b"), Some(22));
        assert_eq!(grok_session_pid_in(active, "c"), None);
        assert_eq!(grok_session_pid_in(b"{}", "a"), None);
    }

    // MARK: Kiro CLI (#238)

    fn kiro_event(hook: &str, extra: Value) -> Vec<u8> {
        let mut event = json!({
            "session_id": "f2946a26-3735-4b08-8d05-c928010302d5",
            "cwd": "/w/rocket", "hook_event_name": hook,
        });
        for (k, v) in extra.as_object().unwrap() {
            event[k] = v.clone();
        }
        envelope("kiro", hook, event)
    }

    #[test]
    fn kiro_sessions_come_through_hooks_and_end_with_the_turn() {
        let mut tracker = Tracker::default();
        feed(&mut tracker, &kiro_event("SessionStart", json!({})), ON);
        feed(
            &mut tracker,
            &kiro_event("UserPromptSubmit", json!({"prompt": "add a retry"})),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].id, "kiro:f2946a26-3735-4b08-8d05-c928010302d5");
        assert_eq!(sessions[0].provider, Provider::Kiro);
        assert_eq!(sessions[0].phase, SessionPhase::Generating);
        feed(
            &mut tracker,
            &kiro_event(
                "PreToolUse",
                json!({"tool_name": "execute_bash", "tool_input": {"command": "cargo test"}}),
            ),
            ON,
        );
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::RunningTool);
        feed(&mut tracker, &kiro_event("Stop", json!({})), ON);
        let (sessions, _) = snap(&mut tracker, NOW, true);
        assert_eq!(sessions[0].phase, SessionPhase::Finished);
        feed(&mut tracker, &kiro_event("SessionEnd", json!({})), ON);
        assert!(snap(&mut tracker, NOW, true).0.is_empty());
        assert_eq!(name(Provider::Kiro, "execute_bash"), "Bash");
        assert_eq!(name(Provider::Kiro, "fs_read"), "Read");
        assert_eq!(Provider::from_key("kiro"), Some(Provider::Kiro));
    }

    #[test]
    fn kiro_hooks_are_a_file_of_the_islands_own_and_hold_its_permission() {
        let exe = Path::new("C:/Openbar/Openbar.exe");
        let file: Value = serde_json::from_slice(&installer::kiro_file(exe, "app")).unwrap();
        assert_eq!(file["version"], "v1");
        let hooks = file["hooks"].as_array().unwrap();
        assert_eq!(hooks.len(), installer::KIRO_EVENTS.len());
        let pre = hooks.iter().find(|h| h["trigger"] == "PreToolUse").unwrap();
        assert_eq!(pre["matcher"], "*");
        assert_eq!(pre["enabled"], true);
        assert_eq!(pre["name"], "openbar-app-PreToolUse");
        assert_eq!(pre["timeout"], installer::EVENT_TIMEOUT);
        let command = pre["action"]["command"].as_str().unwrap();
        assert!(
            command.starts_with("C:/Openbar/Openbar.exe --hook --agent kiro --event PreToolUse")
        );
        let ask = hooks
            .iter()
            .find(|h| h["trigger"] == "PermissionRequest")
            .unwrap();
        assert_eq!(ask["matcher"], "*");
        assert_eq!(ask["timeout"], crate::hooks::installer::PERMISSION_TIMEOUT);
        let stop = hooks.iter().find(|h| h["trigger"] == "Stop").unwrap();
        assert!(stop.get("matcher").is_none());
        assert!(
            installer::kiro_hooks(Path::new("/h"), "app").ends_with("hooks/openbar-app.json")
                || std::env::var_os("KIRO_HOME").is_some()
        );
        assert_eq!(command_name(Provider::Kiro), Some("kiro-cli"));
        assert_eq!(
            start_arguments(Provider::Kiro, "fix it"),
            vec!["chat", "fix it"]
        );
        assert!(Provider::Kiro.answers_permissions());
        assert!(Provider::HOOK_AGENTS.contains(&Provider::Kiro) && Provider::Kiro.installs_hooks());
    }

    // MARK: ZCode (#245)

    fn zcode(event: &str, extra: Value) -> Vec<u8> {
        let mut json = json!({
            "hookEventName": event, "hook_event_name": event, "sessionId": "ses_7f3a", "session_id": "ses_7f3a",
            "agentName": "build", "mode": "build", "permission_mode": "build", "cwd": "C:/w/rocket",
            "traceId": "tr_1", "transcript_path": "C:/t/zcode-hook-a1/transcript.jsonl",
        });
        for (key, value) in extra.as_object().unwrap() {
            json[key] = value.clone();
        }
        envelope("zcode", event, json)
    }

    fn zcode_tool(name: &str, call: &str, input: Value) -> Value {
        json!({ "toolName": name, "tool_name": name, "toolCallId": call, "tool_use_id": call,
                "toolInput": input.clone(), "tool_input": input })
    }

    #[test]
    fn a_zcode_session_is_told_by_its_hooks() {
        let mut t = Tracker::default();
        feed(
            &mut t,
            &zcode(
                "SessionStart",
                json!({ "source": "startup", "model": "mock/glm-5.3" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].id, "zcode:ses_7f3a");
        assert_eq!(listed[0].provider, Provider::Zcode);
        assert_eq!(listed[0].phase, SessionPhase::Idle);
        assert_eq!(listed[0].model.as_deref(), Some("glm-5.3"));
        feed(
            &mut t,
            &zcode("UserPromptSubmit", json!({ "prompt": "clean up" })),
            ON,
        );
        let shell = zcode_tool("Bash", "call_1", json!({ "command": "rm -rf build" }));
        feed(&mut t, &zcode("PreToolUse", shell.clone()), ON);
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        // Its permission hook waits for the island; every other hook is let go.
        let asked = zcode("PermissionRequest", shell.clone());
        assert!(waits(&asked) && !waits(&zcode("PreToolUse", shell.clone())));
        let decoded = decode(&asked, NOW, OFF).unwrap();
        assert_eq!(
            decoded.permission,
            Some(("ses_7f3a".into(), "call_1".into()))
        );
        let Kind::HeldPermission(permission) = &decoded.events[0].kind else {
            panic!("a held permission: {:?}", decoded.events);
        };
        assert_eq!(permission.tool, "Bash");
        assert_eq!(permission.detail, "rm -rf build");
        feed(&mut t, &asked, ON);
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        // Answered in ZCode first: the tool runs, and its PostToolUse settles the card.
        feed(&mut t, &zcode("PostToolUse", shell), ON);
        let listed = snap(&mut t, NOW, true).0;
        assert!(listed[0].permission.is_none());
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        feed(
            &mut t,
            &zcode("Stop", json!({ "last_assistant_message": "Cleaned." })),
            ON,
        );
        let listed = snap(&mut t, NOW + 1.0, true).0;
        assert_eq!(listed[0].phase, SessionPhase::Finished);
        assert_eq!(listed[0].last_text.as_deref(), Some("Cleaned."));
        // No hook at its end: the row goes with its process.
        t.prune(NOW, |_| false);
        assert!(snap(&mut t, NOW, true).0.is_empty());
    }

    #[test]
    fn a_zcode_question_is_answered_with_its_input() {
        let asking = zcode_tool(
            "AskUserQuestion",
            "call_q",
            json!({ "questions": [{
            "question": "Which database?", "header": "DB", "multiSelect": false,
            "options": [{ "label": "Postgres" }, { "label": "SQLite" }] }] }),
        );
        let decoded = decode(&zcode("PermissionRequest", asking), NOW, ON).unwrap();
        let Kind::HeldPermission(permission) = &decoded.events[0].kind else {
            panic!("a held question");
        };
        assert_eq!(permission.questions[0].question, "Which database?");
        let input = decoded.input.expect("the question's input is kept");
        let mut picked = BTreeMap::new();
        picked.insert(
            "Which database?".to_owned(),
            vec!["Postgres".to_owned(), "SQLite".to_owned()],
        );
        use super::super::hook_message::{DENY_MESSAGE, Decision, SKIP_MESSAGE};
        let answered: Value =
            serde_json::from_slice(&zcode_reply(&Decision::Answer(picked), Some(&input)).unwrap())
                .unwrap();
        let decision = &answered["hookSpecificOutput"]["decision"];
        assert_eq!(
            answered["hookSpecificOutput"]["hookEventName"],
            "PermissionRequest"
        );
        assert_eq!(decision["behavior"], "allow");
        assert_eq!(
            decision["updatedInput"]["answers"]["Which database?"],
            "Postgres, SQLite"
        );
        assert_eq!(decision["updatedInput"]["questions"][0]["header"], "DB");
        assert!(zcode_reply(&Decision::Answer(BTreeMap::new()), None).is_none());
        let deny: Value =
            serde_json::from_slice(&zcode_reply(&Decision::Deny, None).unwrap()).unwrap();
        assert_eq!(
            deny["hookSpecificOutput"]["decision"]["message"],
            DENY_MESSAGE
        );
        let skip: Value =
            serde_json::from_slice(&zcode_reply(&Decision::Deny, Some(&input)).unwrap()).unwrap();
        assert_eq!(
            skip["hookSpecificOutput"]["decision"]["message"],
            SKIP_MESSAGE
        );
        let always: Value =
            serde_json::from_slice(&zcode_reply(&Decision::AllowAlways, None).unwrap()).unwrap();
        assert_eq!(
            always["hookSpecificOutput"]["decision"],
            json!({ "behavior": "allow" })
        );
        // A question the island can't show is answered in ZCode.
        let bare = decode(
            &zcode(
                "PermissionRequest",
                zcode_tool("AskUserQuestion", "q2", json!({ "questions": "?" })),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert!(bare.permission.is_none() && bare.events[0].kind == Kind::Question);
    }

    #[test]
    fn zcode_names_its_model_project_and_command() {
        assert_eq!(zcode_model(Some("zai/glm-5.3")).as_deref(), Some("glm-5.3"));
        assert_eq!(zcode_model(Some("glm-5")).as_deref(), Some("glm-5"));
        assert_eq!(zcode_model(Some("x/")), None);
        assert_eq!(zcode_model(None), None);
        assert_eq!(
            zcode_project("C:\\Users\\a\\.zcode\\workspace\\draft-4e56"),
            ZCODE_TASK
        );
        assert_eq!(
            zcode_project("/home/a/.zcode/workspace/default"),
            ZCODE_TASK
        );
        assert_eq!(zcode_project("/home/a/code/rocket"), "rocket");
        assert_eq!(command_name(Provider::Zcode), Some("zcode"));
        assert!(start_arguments(Provider::Zcode, "go").is_empty());
        assert!(!starts_with_prompt(Provider::Zcode) && starts_with_prompt(Provider::Grok));
        assert!(takes_one_return(Provider::Zcode) && !takes_one_return(Provider::Gemini));
        assert_eq!(name(Provider::Zcode, "ApplyPatch"), "Edit");
        assert_eq!(name(Provider::Zcode, "Bash"), "Bash");
        assert!(Provider::Zcode.answers_permissions());
        assert!(Provider::INSTALLED_AGENTS.windows(6).any(|w| w
            == [
                Provider::Zcode,
                Provider::Hermes,
                Provider::Qwen,
                Provider::Droid,
                Provider::Kimi,
                Provider::Kiro
            ]));
        assert_eq!(Provider::from_key("zcode"), Some(Provider::Zcode));
    }

    #[test]
    fn zcode_hooks_go_beside_the_persons_own_and_come_out_alone() {
        let exe = Path::new("C:/Openbar/Openbar.exe");
        let mine = json!({ "mcp": { "servers": {} }, "hooks": { "timeoutMs": 30000, "events": {
            "Stop": [{ "hooks": [{ "type": "process", "command": "say", "args": ["done"] }] }] } } });
        let installed = installer::zcode_installing(&mine, exe, "app");
        let events = installed["hooks"]["events"].as_object().unwrap();
        assert_eq!(events.len(), installer::ZCODE_EVENTS.len());
        assert_eq!(installed["hooks"]["enabled"], true);
        assert_eq!(installed["hooks"]["timeoutMs"], 30000);
        assert!(installed["mcp"].is_object());
        assert_eq!(events["Stop"].as_array().unwrap().len(), 2);
        assert_eq!(events["Stop"][0]["hooks"][0]["command"], "say");
        let pre = &events["PreToolUse"][0];
        assert_eq!(pre["matcher"], "*");
        assert!(events["SessionStart"][0].get("matcher").is_none());
        assert_eq!(pre["hooks"][0]["type"], "process");
        assert_eq!(pre["hooks"][0]["command"], "C:/Openbar/Openbar.exe");
        assert_eq!(
            pre["hooks"][0]["timeoutMs"],
            installer::EVENT_TIMEOUT * 1000
        );
        assert_eq!(
            events["PermissionRequest"][0]["hooks"][0]["timeoutMs"],
            600_000
        );
        assert_eq!(
            pre["hooks"][0]["args"],
            json!([
                "--hook",
                "--agent",
                "zcode",
                "--event",
                "PreToolUse",
                "--marker",
                "openbar-hook",
                "--app",
                "app"
            ])
        );
        assert_eq!(
            installer::zcode_state(&installed, exe, "app"),
            installer::State::Installed
        );
        assert_eq!(
            installer::zcode_state(&installed, Path::new("D:/Other.exe"), "app"),
            installer::State::Outdated
        );
        assert_eq!(
            installer::zcode_state(&mine, exe, "app"),
            installer::State::Missing
        );
        let mut off = installed.clone();
        off["hooks"]["enabled"] = json!(false);
        assert_eq!(
            installer::zcode_state(&off, exe, "app"),
            installer::State::Outdated
        );
        // Installing again changes nothing.
        assert_eq!(
            installer::zcode_installing(&installed, exe, "app"),
            installed
        );
        // Remove leaves the person's hook, and hooks on for it.
        let removed = installer::zcode_removing(&installed, "app", Some(None));
        assert_eq!(
            removed["hooks"]["events"]["Stop"].as_array().unwrap().len(),
            1
        );
        assert_eq!(removed["hooks"]["enabled"], true);
        assert_eq!(removed["hooks"]["timeoutMs"], 30000);
        // No file before: nothing of the island's stays behind.
        let fresh = installer::zcode_installing(&json!({}), exe, "app");
        assert_eq!(
            installer::zcode_removing(&fresh, "app", Some(None)),
            json!({})
        );
        // Off before, off again; unknown, the switch is left.
        let was_off =
            installer::zcode_installing(&json!({ "hooks": { "enabled": false } }), exe, "app");
        assert_eq!(
            installer::zcode_removing(&was_off, "app", Some(Some(false)))["hooks"]["enabled"],
            false
        );
        assert_eq!(
            installer::zcode_removing(&was_off, "app", None)["hooks"]["enabled"],
            true
        );
        assert!(installer::zcode_config(Path::new("/h")).ends_with(".zcode/cli/config.json"));
        assert!(!installer::FOLDERS_BY_HAND.contains(&Provider::Zcode));
    }

    // MARK: Hermes (#244)

    fn hermes(event: &str, tool: Option<&str>, input: Value, extra: Value) -> Vec<u8> {
        envelope(
            "hermes",
            event,
            json!({
                "hook_event_name": event, "session_id": "local-5bae", "cwd": "/home/me/.hermes/hermes-agent",
                "profile": "default", "tool_name": tool, "tool_input": if tool.is_some() { input } else { Value::Null },
                "extra": extra,
            }),
        )
    }

    #[test]
    fn a_hermes_session_is_told_by_its_hooks() {
        let opened = decode(
            &hermes(
                "on_session_open",
                None,
                Value::Null,
                json!({ "platform": "cli", "reason": "create" }),
            ),
            NOW,
            ON,
        )
        .unwrap();
        assert_eq!(
            opened
                .events
                .iter()
                .map(|e| e.kind.clone())
                .collect::<Vec<_>>(),
            vec![Kind::Client("cli".into()), Kind::Started]
        );
        // The gateway's folder is never taken for the session's.
        assert!(opened.events.iter().all(|e| e.cwd.is_none()));
        let mut t = Tracker::default();
        feed(
            &mut t,
            &hermes(
                "on_session_open",
                None,
                Value::Null,
                json!({ "platform": "cli" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].id, "hermes:local-5bae");
        assert_eq!(listed[0].provider, Provider::Hermes);
        assert_eq!(listed[0].phase, SessionPhase::Idle);
        feed(
            &mut t,
            &hermes(
                "pre_llm_call",
                None,
                Value::Null,
                json!({ "user_message": "tidy", "model": "anthropic/claude-sonnet-4.6", "platform": "cli" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].phase, SessionPhase::Generating);
        assert_eq!(
            listed[0].model.as_deref(),
            Some("anthropic/claude-sonnet-4.6")
        );
        feed(
            &mut t,
            &hermes(
                "pre_tool_call",
                Some("terminal"),
                json!({ "command": "git status" }),
                json!({ "tool_call_id": "call_1" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].phase, SessionPhase::RunningTool);
        assert_eq!(
            listed[0].current_tool.as_ref().map(|t| t.name.as_str()),
            Some("Bash")
        );
        feed(
            &mut t,
            &hermes(
                "post_tool_call",
                Some("terminal"),
                json!({ "command": "git status" }),
                json!({ "tool_call_id": "call_1", "status": "ok" }),
            ),
            ON,
        );
        let patch = json!({ "path": "/w/a.py", "old_string": "a", "new_string": "b" });
        feed(
            &mut t,
            &hermes(
                "pre_tool_call",
                Some("patch"),
                patch.clone(),
                json!({ "tool_call_id": "call_2" }),
            ),
            ON,
        );
        feed(
            &mut t,
            &hermes(
                "post_tool_call",
                Some("patch"),
                patch,
                json!({ "tool_call_id": "call_2", "status": "error" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        assert_eq!(listed[0].timeline.len(), 2);
        assert!(!listed[0].timeline[0].failed);
        assert_eq!(listed[0].timeline[1].name, "Edit");
        assert!(listed[0].timeline[1].failed);
        feed(
            &mut t,
            &hermes(
                "on_session_end",
                None,
                Value::Null,
                json!({ "completed": true, "failed": false, "interrupted": false }),
            ),
            ON,
        );
        assert_eq!(
            snap(&mut t, NOW + 1.0, true).0[0].phase,
            SessionPhase::Finished
        );
        // An interrupted turn is no notice of work done; flags may come as text.
        feed(
            &mut t,
            &hermes(
                "pre_llm_call",
                None,
                Value::Null,
                json!({ "user_message": "again" }),
            ),
            ON,
        );
        feed(
            &mut t,
            &hermes(
                "on_session_end",
                None,
                Value::Null,
                json!({ "completed": "False", "interrupted": "True" }),
            ),
            ON,
        );
        assert_eq!(snap(&mut t, NOW + 1.0, true).0[0].phase, SessionPhase::Idle);
        feed(
            &mut t,
            &hermes(
                "on_session_finalize",
                None,
                Value::Null,
                json!({ "reason": "cli_close" }),
            ),
            ON,
        );
        assert!(snap(&mut t, NOW, true).0.is_empty());
        // A session whose client wasn't found lives in the gateway: it goes once long quiet.
        let mut lost = Tracker::default();
        lost.ingest(
            AgentEvent {
                provider: Provider::Hermes,
                session_id: "s2".into(),
                pid: 0,
                cwd: Some("/w".into()),
                date: NOW,
                kind: Kind::Started,
            },
            NOW,
        );
        lost.prune(NOW + 60.0, |_| false);
        assert_eq!(snap(&mut lost, NOW, true).0.len(), 1);
        lost.prune(NOW + QUIET_FOR + 1.0, |_| false);
        assert!(snap(&mut lost, NOW, true).0.is_empty());
    }

    #[test]
    fn hermes_asks_on_the_islands_card_or_in_hermes() {
        let mut t = Tracker::default();
        feed(
            &mut t,
            &hermes(
                "on_session_open",
                None,
                Value::Null,
                json!({ "platform": "cli" }),
            ),
            ON,
        );
        feed(
            &mut t,
            &hermes(
                "on_human_input_request",
                None,
                Value::Null,
                json!({ "kind": "approval", "request_id": "r1", "prompt": "rm -rf build" }),
            ),
            OFF,
        );
        let listed = snap(&mut t, NOW, false).0;
        assert_eq!(listed[0].phase, SessionPhase::WaitingPermission);
        let asked = listed[0]
            .permission
            .as_ref()
            .expect("a card the island answers");
        assert_eq!(
            (
                asked.request_id.as_str(),
                asked.tool.as_str(),
                asked.detail.as_str()
            ),
            ("r1", "Bash", "rm -rf build")
        );
        assert!(asked.content.as_ref().is_some_and(|c| c.complete));
        assert_eq!(
            crate::sessions::service::hermes_keys(
                &crate::sessions::hook_message::Decision::Deny,
                asked
            ),
            Some(vec![
                crate::hosts::Key::Down,
                crate::hosts::Key::Down,
                crate::hosts::Key::Down,
                crate::hosts::Key::Enter
            ])
        );
        assert_eq!(
            crate::sessions::service::hermes_keys(
                &crate::sessions::hook_message::Decision::Allow,
                asked
            ),
            Some(vec![crate::hosts::Key::Enter])
        );
        feed(
            &mut t,
            &hermes(
                "on_human_input_resolved",
                None,
                Value::Null,
                json!({ "kind": "approval", "request_id": "r1" }),
            ),
            ON,
        );
        assert!(snap(&mut t, NOW, true).0[0].permission.is_none());
        // A one-choice question is answered with its number.
        let question =
            json!({ "questions": [{ "question": "Which color?", "choices": ["Red", "Blue"] }] });
        feed(
            &mut t,
            &hermes(
                "pre_tool_call",
                Some("clarify"),
                question.clone(),
                json!({ "tool_call_id": "q" }),
            ),
            ON,
        );
        feed(
            &mut t,
            &hermes(
                "on_human_input_request",
                None,
                Value::Null,
                json!({ "kind": "clarify", "request_id": "q1" }),
            ),
            ON,
        );
        let listed = snap(&mut t, NOW, true).0;
        let asked = listed[0].permission.clone().expect("the question's card");
        assert_eq!(asked.request_id, "q1");
        assert_eq!(
            asked.questions[0]
                .options
                .iter()
                .map(|o| o.label.as_str())
                .collect::<Vec<_>>(),
            vec!["Red", "Blue"]
        );
        assert!(
            listed[0]
                .timeline
                .iter()
                .all(|t| t.name != "AskUserQuestion")
        );
        let picked: BTreeMap<String, Vec<String>> =
            [("Which color?".to_owned(), vec!["Blue".to_owned()])].into();
        assert_eq!(
            crate::sessions::service::hermes_keys(
                &crate::sessions::hook_message::Decision::Answer(picked.clone()),
                &asked
            ),
            None,
            "a question is never answered with keys: it goes through the gateway"
        );
        assert_eq!(
            crate::sessions::hermes::gateway::answer(
                &crate::sessions::hook_message::Decision::Answer(picked),
                &asked
            ),
            Some(crate::sessions::hermes::gateway::Answer::Clarify(vec![
                Some(vec!["Blue".to_owned()])
            ]))
        );
        assert_eq!(
            crate::sessions::service::hermes_keys(
                &crate::sessions::hook_message::Decision::Allow,
                &asked
            ),
            None
        );
        feed(
            &mut t,
            &hermes(
                "post_tool_call",
                Some("clarify"),
                question,
                json!({ "tool_call_id": "q", "status": "ok" }),
            ),
            ON,
        );
        assert!(snap(&mut t, NOW, true).0[0].permission.is_none());
        // Several questions, a free answer and many picks are on the card too.
        let mut several = Tracker::default();
        feed(
            &mut several,
            &hermes(
                "pre_tool_call",
                Some("clarify"),
                json!({ "questions": [
                    { "question": "A?", "choices": ["x", " "] },
                    { "question": "Why?" },
                    { "question": "Which?", "choices": ["a", "b"], "multi_select": true }
                ] }),
                json!({}),
            ),
            ON,
        );
        feed(
            &mut several,
            &hermes(
                "on_human_input_request",
                None,
                Value::Null,
                json!({ "kind": "clarify", "request_id": "q2" }),
            ),
            ON,
        );
        let row = &snap(&mut several, NOW, true).0[0];
        assert_eq!(row.phase, SessionPhase::WaitingPermission);
        let card = row
            .permission
            .as_ref()
            .expect("the questions are on the card");
        assert_eq!(
            card.questions
                .iter()
                .map(|q| (q.question.as_str(), q.options.len(), q.multi_select))
                .collect::<Vec<_>>(),
            vec![("A?", 1, false), ("Why?", 0, false), ("Which?", 2, true)]
        );
        let picks: BTreeMap<String, Vec<String>> =
            [("Which?".to_owned(), vec!["a".to_owned(), "b".to_owned()])].into();
        assert_eq!(
            crate::sessions::hermes::gateway::answer(
                &crate::sessions::hook_message::Decision::Answer(picks),
                card
            ),
            Some(crate::sessions::hermes::gateway::Answer::Clarify(vec![
                None,
                None,
                Some(vec!["a".to_owned(), "b".to_owned()])
            ])),
            "each question gets its own answer, one left out skipped"
        );
        assert_eq!(
            crate::sessions::hermes::gateway::answer(
                &crate::sessions::hook_message::Decision::Deny,
                card
            ),
            Some(crate::sessions::hermes::gateway::Answer::Clarify(vec![
                None, None, None
            ])),
            "Skip leaves every question unanswered"
        );
        assert!(
            hermes_question(
                json!({ "questions": [{ "question": " " }] })
                    .as_object()
                    .unwrap(),
                NOW
            )
            .is_none()
        );
        // Its Ink UI's prompt is on the card too, answered through the gateway.
        let mut tui = Tracker::default();
        feed(
            &mut tui,
            &hermes(
                "on_session_open",
                None,
                Value::Null,
                json!({ "platform": "tui" }),
            ),
            ON,
        );
        feed(
            &mut tui,
            &hermes(
                "on_human_input_request",
                None,
                Value::Null,
                json!({ "kind": "approval", "request_id": "r", "prompt": "x" }),
            ),
            ON,
        );
        let row = &snap(&mut tui, NOW, true).0[0];
        assert!(
            row.permission.as_ref().map(|p| p.request_id.as_str()) == Some("r")
                && row.waiting_for.is_none()
        );
        // The island joining the session to answer doesn't change where it is shown.
        feed(
            &mut tui,
            &hermes(
                "on_session_open",
                None,
                Value::Null,
                json!({ "platform": "cli", "reason": "resume" }),
            ),
            ON,
        );
        assert_eq!(
            tui.entry("hermes:local-5bae")
                .and_then(|e| e.client.as_deref()),
            Some("tui")
        );
    }

    #[test]
    fn hermes_is_named_found_and_started_with_its_first_prompt() {
        assert!(
            Provider::HOOK_AGENTS.contains(&Provider::Hermes)
                && Provider::Hermes.answers_permissions()
        );
        assert_eq!(Provider::from_key("hermes"), Some(Provider::Hermes));
        assert_eq!(command_name(Provider::Hermes), Some("hermes"));
        assert_eq!(
            start_arguments(Provider::Hermes, "go"),
            vec!["chat", "-q", "go"]
        );
        assert!(starts_with_prompt(Provider::Hermes));
        // A second Return would pick Allow once on a prompt the reply opens.
        assert!(takes_one_return(Provider::Hermes));
        assert_eq!(name(Provider::Hermes, "search_files"), "Grep");
        assert!(
            installer::file(Provider::Hermes, Path::new("/h"), "a", None)
                .is_some_and(|p| p.ends_with(".hermes/config.yaml"))
        );
    }

    #[test]
    fn the_islands_hermes_hooks_sit_beside_the_persons_in_config_yaml() {
        let home = std::env::temp_dir().join(format!("openbar-hermes-{:x}", rand_id()));
        let path = home.join(".hermes").join("config.yaml");
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        let mine = "model:\n  default: x\nhooks:\n  on_session_end:\n    - command: ~/mine.sh\n";
        std::fs::write(&path, mine).unwrap();
        let exe = Path::new("/opt/openbar/openbar");
        let app = "com.openbar.test";
        installer::install(Provider::Hermes, &home, exe, "", app).unwrap();
        assert_eq!(
            installer::state(Provider::Hermes, &home, exe, "", app),
            installer::State::Installed
        );
        let text = std::fs::read_to_string(&path).unwrap();
        let read = crate::sessions::hermes::yaml::commands(&text).unwrap();
        assert_eq!(
            read["on_session_end"].first().map(String::as_str),
            Some("~/mine.sh")
        );
        assert_eq!(read["on_session_end"].len(), 2);
        assert_eq!(
            installer::state(Provider::Hermes, &home, Path::new("/other"), "", app),
            installer::State::Outdated
        );
        installer::remove(Provider::Hermes, &home, app).unwrap();
        assert_eq!(std::fs::read_to_string(&path).unwrap(), mine);
        std::fs::write(&path, "hooks: {on_session_open: [{command: x}]}\n").unwrap();
        assert_eq!(
            installer::state(Provider::Hermes, &home, exe, "", app),
            installer::State::Unreadable
        );
        assert!(installer::install(Provider::Hermes, &home, exe, "", app).is_err());
        let _ = std::fs::remove_dir_all(&home);
    }
}
