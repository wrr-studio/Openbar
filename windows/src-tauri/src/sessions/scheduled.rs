// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Start a session later, and queue a prompt for when a turn ends (#512).
//! Kept in step with `SessionSchedule.swift` on the Mac.
//!
//! A scheduled start keeps everything New session would have started with
//! and goes through the same start path at its time. One whose time passed
//! while Openbar was closed or the computer slept is never started by
//! surprise: it turns `missed`, and the island asks Start now or Skip.
//!
//! A queued prompt waits for its session's turn to really end, past any
//! permission or question, and goes in through the normal reply path. Several
//! go one turn apart, in order. One whose session ended stays listed as
//! unsent, so its words are never lost.
//!
//! Both are saved to a file in the app's data folder after every change, and
//! read back at launch.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use super::models::{Session, SessionPhase, Time};

/// How long past its time a start still goes by itself. Later than this, the
/// island was closed or the computer asleep: it asks instead.
pub const GRACE: Time = 120.0;
/// How long a queued prompt waits for the turn it was sent into to show,
/// before the next one may go anyway: an agent that names no turn start.
pub const TURN_SHOWS_WITHIN: Time = 90.0;
/// How long a session with a prompt queued may be missing from the list
/// before the prompt counts as unsent: one that ended says so at once.
pub const MISSING_FOR: Time = 30.0;
/// At most this many waiting, so a stuck loop can't fill the file.
pub const MOST_STARTS: usize = 50;
pub const MOST_PROMPTS: usize = 100;
/// Longest prompt kept, as the reply field allows.
pub const LONGEST_PROMPT: usize = 4000;
/// The file, in the app's data folder.
pub const FILE: &str = "scheduled-sessions.json";

/// What New session starts with: the arguments of `sessions_start`.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct StartRequest {
    pub folder: String,
    pub config_home: Option<String>,
    pub prompt: String,
    pub background: bool,
    pub agent: Option<String>,
    pub model: Option<String>,
    pub effort: Option<String>,
    /// In the folder even while another agent uses it (#686).
    pub same_folder: bool,
    pub safe_commands: Vec<String>,
    /// Asked for from the phone, so nobody is there to answer for its setup.
    pub from_phone: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum StartState {
    /// Waiting for its time.
    #[default]
    Waiting,
    /// Its time passed while Openbar was closed or the computer slept.
    Missed,
    /// Going through the start path now.
    Starting,
    /// The start path said no; `reason` says why, in its words.
    Failed,
    /// Its worktree is being made ready by the setup command (#639).
    SettingUp,
    /// The setup didn't finish: `reason` is "copy", "notRun" or
    /// "interrupted", or none for a command that ended with an error.
    SetupFailed,
}

/// A worktree made for a session that hasn't started in it yet (#639).
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Setup {
    /// The worktree's folder and name, and the folder in it to start in.
    pub worktree: String,
    pub name: String,
    pub folder: String,
    /// The commit it was made from.
    pub base: String,
    /// The one `claude --worktree <name>` opens.
    pub claude: bool,
    pub command: String,
    /// The pictures New session was given, sent once it starts (#659).
    pub images: Vec<String>,
    /// The first files copied into it, how many in all, and those that
    /// couldn't be.
    pub copied: Vec<String>,
    pub copied_count: usize,
    pub missed: Vec<String>,
    /// When the command started, and the last of what it printed.
    pub began: Time,
    pub output: String,
    pub code: Option<i32>,
}

/// A session to start later (`ScheduledStart` in types.ts).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScheduledStart {
    pub id: String,
    /// When, in seconds.
    pub at: Time,
    /// Picked as "when my limit resets": `at` is that reset.
    #[serde(default)]
    pub limit_reset: bool,
    pub request: StartRequest,
    /// The folder's name, as the list shows it.
    pub project: String,
    pub created: Time,
    #[serde(default)]
    pub state: StartState,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
    /// The worktree it starts in, once made.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub setup: Option<Setup>,
}

impl ScheduledStart {
    /// On its way: not to be edited or started again until it answers.
    fn under_way(&self) -> bool {
        matches!(self.state, StartState::Starting | StartState::SettingUp)
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PromptState {
    /// Waiting for the turn to end.
    #[default]
    Waiting,
    /// Being typed into the session.
    Sending,
    /// Its session ended, or the reply could not reach it.
    Unsent,
}

/// A prompt queued for a running session (`QueuedPrompt` in types.ts).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueuedPrompt {
    pub id: String,
    pub session: String,
    pub text: String,
    pub created: Time,
    /// The session's agent, project and name as last seen, for when it is gone.
    #[serde(default)]
    pub provider: String,
    #[serde(default)]
    pub project: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub state: PromptState,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
}

/// What a step hands back to do now, off the lock.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Due {
    /// Scheduled starts to start, by id.
    pub starts: Vec<String>,
    /// Queued prompts to send: (prompt id, session id, text).
    pub prompts: Vec<(String, String, String)>,
}

impl Due {
    pub fn is_empty(&self) -> bool {
        self.starts.is_empty() && self.prompts.is_empty()
    }
}

#[derive(Debug, Default, Serialize, Deserialize)]
#[serde(default)]
struct Saved {
    starts: Vec<ScheduledStart>,
    prompts: Vec<QueuedPrompt>,
}

#[derive(Debug, Default)]
pub struct Schedule {
    starts: Vec<ScheduledStart>,
    prompts: Vec<QueuedPrompt>,
    /// When each session was last sent a queued prompt, so the next one waits
    /// for the turn that one began to end.
    sent: HashMap<String, Sent>,
    /// When each session with a prompt queued was last listed, and when the
    /// first step ran: a session missing from the list for a moment, as
    /// while Openbar starts and finds them again, isn't ended yet.
    seen: HashMap<String, Time>,
    /// When each prompt now sending was handed out, and the turn before it.
    dispatched: HashMap<String, Sent>,
    first_step: Option<Time>,
    path: Option<PathBuf>,
    counter: u64,
}

/// When a queued prompt went, and the turn start its session named then.
#[derive(Debug, Clone, Copy)]
struct Sent {
    at: Time,
    turn_before: Option<Time>,
}

/// The session's turn has really ended: nothing works, waits on the person
/// or is stopped by a limit, and it takes a reply. A command it left running
/// in the background is not its turn.
pub fn turn_ended(session: &Session) -> bool {
    at_rest(session) && session.accepts_replies
}

/// The turn is over and nothing waits on the person, whether or not Openbar
/// can type into the session.
fn at_rest(session: &Session) -> bool {
    matches!(
        session.phase,
        SessionPhase::Finished | SessionPhase::Idle | SessionPhase::Background
    ) && session.permission.is_none()
        && session.later_asks.is_empty()
        && session.waiting_for.is_none()
        && session.ended.is_none()
}

/// The folder's last part, as New session lists it.
pub fn project_of(folder: &str) -> String {
    folder
        .trim_end_matches(['/', '\\'])
        .rsplit(['/', '\\'])
        .next()
        .filter(|name| !name.is_empty())
        .unwrap_or(folder)
        .to_owned()
}

fn clipped(text: &str) -> String {
    text.trim().chars().take(LONGEST_PROMPT).collect()
}

impl Schedule {
    /// Reads what was saved; a start that was going when Openbar quit may
    /// have started, so it asks rather than starting it twice.
    pub fn load(path: PathBuf) -> Self {
        let saved: Saved = std::fs::read(&path)
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        let mut schedule = Self {
            starts: saved.starts,
            prompts: saved.prompts,
            path: Some(path),
            ..Self::default()
        };
        for start in &mut schedule.starts {
            match start.state {
                StartState::Starting => start.state = StartState::Missed,
                // Its command ended with Openbar.
                StartState::SettingUp => {
                    start.state = StartState::SetupFailed;
                    start.reason = Some("interrupted".into());
                }
                _ => {}
            }
        }
        for prompt in &mut schedule.prompts {
            if prompt.state == PromptState::Sending {
                prompt.state = PromptState::Unsent;
                prompt.reason = Some("unknown".into());
            }
        }
        schedule
    }

    fn save(&self) {
        let Some(path) = &self.path else { return };
        let saved = Saved {
            starts: self.starts.clone(),
            prompts: self.prompts.clone(),
        };
        if let Ok(bytes) = serde_json::to_vec_pretty(&saved) {
            write_atomically(path, &bytes);
        }
    }

    fn next_id(&mut self, now: Time) -> String {
        self.counter += 1;
        format!("{:x}-{:x}", (now * 1000.0) as u64, self.counter)
    }

    pub fn starts(&self) -> &[ScheduledStart] {
        &self.starts
    }

    pub fn prompts(&self) -> &[QueuedPrompt] {
        &self.prompts
    }

    pub fn start(&self, id: &str) -> Option<&ScheduledStart> {
        self.starts.iter().find(|s| s.id == id)
    }

    // MARK: Starts

    /// Adds a start; None when the list is full.
    pub fn add(
        &mut self,
        mut request: StartRequest,
        at: Time,
        limit_reset: bool,
        now: Time,
    ) -> Option<String> {
        if self
            .starts
            .iter()
            .filter(|s| s.state == StartState::Waiting)
            .count()
            >= MOST_STARTS
        {
            return None;
        }
        request.prompt = clipped(&request.prompt);
        let id = self.next_id(now);
        self.starts.push(ScheduledStart {
            id: id.clone(),
            at,
            limit_reset,
            project: project_of(&request.folder),
            request,
            created: now,
            state: StartState::Waiting,
            reason: None,
            setup: None,
        });
        self.save();
        Some(id)
    }

    /// Edit: a new time and first prompt. A missed or failed one waits again.
    pub fn update(&mut self, id: &str, at: Time, limit_reset: bool, prompt: &str) -> bool {
        let Some(start) = self
            .starts
            .iter_mut()
            .find(|s| s.id == id && !s.under_way() && s.setup.is_none())
        else {
            return false;
        };
        start.at = at;
        start.limit_reset = limit_reset;
        start.request.prompt = clipped(prompt);
        start.state = StartState::Waiting;
        start.reason = None;
        self.save();
        true
    }

    /// Cancel, or Skip on a missed one.
    pub fn cancel(&mut self, id: &str) -> bool {
        let before = self.starts.len();
        self.starts
            .retain(|s| s.id != id || s.state == StartState::Starting);
        let removed = self.starts.len() != before;
        if removed {
            self.save();
        }
        removed
    }

    /// Start now, or Start anyway after a setup that failed: takes it out of
    /// the wait and hands back what to start.
    pub fn take_now(&mut self, id: &str) -> Option<StartRequest> {
        let start = self
            .starts
            .iter_mut()
            .find(|s| s.id == id && !s.under_way())?;
        start.state = StartState::Starting;
        start.reason = None;
        let request = start.request.clone();
        self.save();
        Some(request)
    }

    /// The start path answered: gone from the list once started, else kept with why.
    pub fn started(&mut self, id: &str, failure: Option<String>) {
        match failure {
            None => self.starts.retain(|s| s.id != id),
            Some(reason) => {
                if let Some(start) = self.starts.iter_mut().find(|s| s.id == id) {
                    start.state = StartState::Failed;
                    start.reason = Some(reason);
                }
            }
        }
        self.save();
    }

    // MARK: Setup (#639)

    /// A start whose worktree is made and whose setup begins, or, with a
    /// `reason`, didn't: the scheduled one `id` names, else a new row.
    pub fn set_up(
        &mut self,
        id: Option<&str>,
        mut request: StartRequest,
        setup: Setup,
        reason: Option<&str>,
        now: Time,
    ) -> String {
        let state = match reason {
            None => StartState::SettingUp,
            Some(_) => StartState::SetupFailed,
        };
        let reason = reason.map(str::to_owned);
        let known = id.and_then(|id| self.starts.iter_mut().find(|s| s.id == id));
        let id = if let Some(start) = known {
            start.state = state;
            start.reason = reason;
            start.setup = Some(setup);
            start.id.clone()
        } else {
            request.prompt = clipped(&request.prompt);
            let id = self.next_id(now);
            self.starts.push(ScheduledStart {
                id: id.clone(),
                at: now,
                limit_reset: false,
                project: project_of(&request.folder),
                request,
                created: now,
                state,
                reason,
                setup: Some(setup),
            });
            id
        };
        self.save();
        id
    }

    /// What the setup command printed so far. Not saved: it comes often.
    pub fn setup_said(&mut self, id: &str, output: String) {
        if let Some(setup) = self
            .starts
            .iter_mut()
            .find(|s| s.id == id && s.state == StartState::SettingUp)
            .and_then(|s| s.setup.as_mut())
        {
            setup.output = output;
        }
    }

    /// The setup command ended: with no `failure` the start is on its way.
    /// False for one no longer listed.
    pub fn setup_ended(&mut self, id: &str, code: Option<i32>, failure: Option<&str>) -> bool {
        let Some(start) = self
            .starts
            .iter_mut()
            .find(|s| s.id == id && s.state == StartState::SettingUp)
        else {
            return false;
        };
        if let Some(setup) = &mut start.setup {
            setup.code = code;
        }
        let ok = failure.is_none() && code == Some(0);
        start.state = if ok {
            StartState::Starting
        } else {
            StartState::SetupFailed
        };
        start.reason = failure.map(str::to_owned);
        self.save();
        true
    }

    /// Try again: the setup of a start whose setup failed runs once more.
    pub fn set_up_again(&mut self, id: &str, now: Time) -> Option<ScheduledStart> {
        let start = self
            .starts
            .iter_mut()
            .find(|s| s.id == id && s.state == StartState::SetupFailed)?;
        let setup = start.setup.as_mut()?;
        setup.output.clear();
        setup.code = None;
        setup.began = now;
        start.state = StartState::SettingUp;
        start.reason = None;
        let start = start.clone();
        self.save();
        Some(start)
    }

    // MARK: Prompts

    /// Queues a prompt for a session; None for an empty one or a full queue.
    pub fn queue(&mut self, session: &Session, text: &str, now: Time) -> Option<String> {
        let text = clipped(text);
        if text.is_empty() || self.prompts.len() >= MOST_PROMPTS {
            return None;
        }
        let id = self.next_id(now);
        self.prompts.push(QueuedPrompt {
            id: id.clone(),
            session: session.id.clone(),
            text,
            created: now,
            provider: session.provider.key().to_owned(),
            project: session.project.clone(),
            name: session.name.clone(),
            state: PromptState::Waiting,
            reason: None,
        });
        self.save();
        Some(id)
    }

    /// Edit, while it still waits.
    pub fn edit(&mut self, id: &str, text: &str) -> bool {
        let text = clipped(text);
        let Some(prompt) = self
            .prompts
            .iter_mut()
            .find(|p| p.id == id && p.state != PromptState::Sending)
        else {
            return false;
        };
        if text.is_empty() {
            return false;
        }
        prompt.text = text;
        self.save();
        true
    }

    /// Remove, waiting or unsent.
    pub fn remove(&mut self, id: &str) -> bool {
        let before = self.prompts.len();
        self.prompts
            .retain(|p| p.id != id || p.state == PromptState::Sending);
        let removed = self.prompts.len() != before;
        if removed {
            self.save();
        }
        removed
    }

    /// The reply path answered. A session busy with a question again keeps
    /// it waiting; any other refusal leaves it unsent, never dropped.
    pub fn sent(&mut self, id: &str, refusal: Option<&str>, now: Time) {
        let Some(index) = self.prompts.iter().position(|p| p.id == id) else {
            return;
        };
        match refusal {
            None => {
                let prompt = self.prompts.remove(index);
                let sent = self.dispatched.remove(id).unwrap_or(Sent {
                    at: now,
                    turn_before: None,
                });
                self.sent.insert(prompt.session, sent);
            }
            Some("waiting") => {
                self.dispatched.remove(id);
                self.prompts[index].state = PromptState::Waiting;
            }
            Some(reason) => {
                self.dispatched.remove(id);
                self.prompts[index].state = PromptState::Unsent;
                self.prompts[index].reason = Some(reason.to_owned());
            }
        }
        self.save();
    }

    // MARK: Step

    /// Moves everything along at `now` and hands back what is due. Called
    /// each time the service publishes; nothing here starts or sends.
    pub fn step(&mut self, sessions: &[Session], now: Time) -> Due {
        let mut due = Due::default();
        let mut changed = false;
        for start in &mut self.starts {
            if start.state != StartState::Waiting || now < start.at {
                continue;
            }
            if now - start.at > GRACE {
                start.state = StartState::Missed;
            } else {
                start.state = StartState::Starting;
                due.starts.push(start.id.clone());
            }
            changed = true;
        }

        let launched = *self.first_step.get_or_insert(now);
        for session in sessions {
            // At rest where nothing can be typed in counts as missing: its
            // host may still be found, but a prompt can't wait on it forever.
            let reachable = session.accepts_replies || !at_rest(session);
            if reachable && self.prompts.iter().any(|p| p.session == session.id) {
                self.seen.insert(session.id.clone(), now);
            }
        }
        // A session with a prompt on its way is taken until the reply returns.
        let mut taken: Vec<String> = self
            .prompts
            .iter()
            .filter(|p| p.state == PromptState::Sending)
            .map(|p| p.session.clone())
            .collect();
        for prompt in &mut self.prompts {
            if prompt.state != PromptState::Waiting {
                continue;
            }
            let listed = sessions.iter().find(|s| s.id == prompt.session);
            let last = self.seen.get(&prompt.session).copied().unwrap_or(launched);
            let Some(session) = listed.filter(|s| s.ended.is_none()) else {
                // Ended, or gone from the list for a while: kept, unsent.
                if listed.is_none() && now - last <= MISSING_FOR {
                    continue;
                }
                prompt.state = PromptState::Unsent;
                prompt.reason = Some("ended".into());
                changed = true;
                continue;
            };
            if at_rest(session) && !session.accepts_replies {
                if now - last > MISSING_FOR {
                    prompt.state = PromptState::Unsent;
                    prompt.reason = Some("unreachable".into());
                    changed = true;
                }
                continue;
            }
            if prompt.project != session.project || prompt.name != session.name {
                prompt.project = session.project.clone();
                prompt.name = session.name.clone();
                changed = true;
            }
            // One per session per turn, the oldest first.
            if taken.contains(&session.id) || !turn_ended(session) {
                taken.push(session.id.clone());
                continue;
            }
            taken.push(session.id.clone());
            // After a queued prompt went, the next waits for the turn it began.
            // A turn began once the session names a start other than the one
            // it had when the prompt went: an agent starts it within moments.
            if let Some(sent) = self.sent.get(&session.id) {
                let began = session.turn_started.is_some()
                    && session.turn_started != sent.turn_before
                    && session.turn_started.is_some_and(|t| t >= sent.at - 1.0);
                if !began && now - sent.at < TURN_SHOWS_WITHIN {
                    continue;
                }
            }
            prompt.state = PromptState::Sending;
            self.dispatched.insert(
                prompt.id.clone(),
                Sent {
                    at: now,
                    turn_before: session.turn_started,
                },
            );
            due.prompts
                .push((prompt.id.clone(), session.id.clone(), prompt.text.clone()));
            changed = true;
        }
        self.sent
            .retain(|id, _| sessions.iter().any(|s| &s.id == id));
        let prompts = &self.prompts;
        self.seen
            .retain(|id, _| prompts.iter().any(|p| &p.session == id));
        if changed {
            self.save();
        }
        due
    }
}

/// Writes next to the file and renames over it, so a crash mid-write keeps the old list.
pub fn write_atomically(path: &Path, bytes: &[u8]) {
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let temporary = path.with_extension("json.tmp");
    if std::fs::write(&temporary, bytes).is_ok() && std::fs::rename(&temporary, path).is_err() {
        let _ = std::fs::write(path, bytes);
        let _ = std::fs::remove_file(&temporary);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sessions::models::Provider;

    fn session(id: &str, phase: SessionPhase) -> Session {
        let mut s = crate::sessions::models::tests::session(id, phase, 0.0, "shop");
        s.accepts_replies = true;
        s.provider = Provider::Claude;
        s
    }

    fn request(folder: &str) -> StartRequest {
        StartRequest {
            folder: folder.into(),
            prompt: "  run the tests  ".into(),
            background: true,
            agent: Some("codex".into()),
            model: Some("gpt-5.5".into()),
            effort: Some("high".into()),
            same_folder: true,
            safe_commands: vec!["cargo test".into()],
            ..StartRequest::default()
        }
    }

    fn temp_file(name: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("openbar-schedule-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        dir.join(FILE)
    }

    #[test]
    fn a_start_goes_at_its_time_with_every_choice() {
        let mut schedule = Schedule::default();
        let id = schedule
            .add(request("C:\\code\\shop\\"), 1_000.0, false, 900.0)
            .unwrap();
        assert_eq!(schedule.starts()[0].project, "shop");
        assert!(schedule.step(&[], 999.0).is_empty(), "not before its time");
        let due = schedule.step(&[], 1_000.5);
        assert_eq!(due.starts, vec![id.clone()]);
        assert_eq!(schedule.starts()[0].state, StartState::Starting);
        assert!(schedule.step(&[], 1_001.0).starts.is_empty(), "only once");
        let request = schedule.take_now(&id);
        assert!(request.is_none(), "a start under way is not taken twice");
        schedule.started(&id, None);
        assert!(schedule.starts().is_empty());
    }

    #[test]
    fn the_prompt_and_options_are_kept_as_picked() {
        let mut schedule = Schedule::default();
        let id = schedule
            .add(request("/home/a/api"), 50.0, true, 0.0)
            .unwrap();
        let kept = &schedule.start(&id).unwrap().request;
        assert_eq!(kept.prompt, "run the tests");
        assert_eq!(kept.agent.as_deref(), Some("codex"));
        assert_eq!(kept.model.as_deref(), Some("gpt-5.5"));
        assert_eq!(kept.effort.as_deref(), Some("high"));
        assert!(kept.same_folder && kept.background);
        assert_eq!(kept.safe_commands, vec!["cargo test".to_owned()]);
        assert!(schedule.start(&id).unwrap().limit_reset);
    }

    fn made(command: &str) -> Setup {
        Setup {
            worktree: "/p/.openbar/worktrees/fix".into(),
            command: command.into(),
            ..Setup::default()
        }
    }

    #[test]
    fn a_setup_has_a_row_until_its_session_starts() {
        let file = temp_file("setup");
        let mut schedule = Schedule::load(file.clone());
        let pictures = vec!["/tmp/shot 1.png".to_owned()];
        let setup = Setup {
            images: pictures.clone(),
            ..made("npm ci")
        };
        let id = schedule.set_up(None, request("/p"), setup, None, 5.0);
        assert_eq!(schedule.starts()[0].state, StartState::SettingUp);
        assert!(schedule.take_now(&id).is_none(), "not before it ended");
        assert!(schedule.step(&[], 6.0).is_empty(), "its time isn't awaited");
        schedule.setup_said(&id, "added 3".into());
        assert!(schedule.setup_ended(&id, Some(1), None));
        let row = &schedule.starts()[0];
        assert_eq!(row.state, StartState::SetupFailed);
        let setup = row.setup.as_ref().unwrap();
        assert_eq!((setup.code, setup.output.as_str()), (Some(1), "added 3"));
        assert!(!schedule.update(&id, 9.0, false, "x"), "nothing to edit");

        let again = schedule.set_up_again(&id, 7.0).unwrap();
        assert_eq!(again.setup.unwrap().output, "");
        assert!(schedule.set_up_again(&id, 7.0).is_none(), "once at a time");
        // Openbar quit meanwhile: it asks, with the worktree still known.
        let mut schedule = Schedule::load(file.clone());
        let row = &schedule.starts()[0];
        assert_eq!(row.state, StartState::SetupFailed);
        assert_eq!(row.reason.as_deref(), Some("interrupted"));
        let kept = &row.setup.as_ref().unwrap().images;
        assert_eq!(kept, &pictures, "the pictures wait with it");
        assert!(schedule.take_now(&id).is_some(), "Start anyway");
        schedule.started(&id, Some("unavailable".into()));
        assert!(schedule.start(&id).unwrap().setup.is_some());
        assert!(schedule.cancel(&id));
        let _ = std::fs::remove_dir_all(file.parent().unwrap());
    }

    #[test]
    fn a_scheduled_start_is_set_up_on_its_own_row() {
        let mut schedule = Schedule::default();
        let id = schedule.add(request("/p"), 10.0, false, 0.0).unwrap();
        schedule.step(&[], 10.0);
        let same = schedule.set_up(Some(&id), request("/p"), made("npm ci"), None, 11.0);
        assert_eq!((same.as_str(), schedule.starts().len()), (id.as_str(), 1));
        assert!(schedule.setup_ended(&id, Some(0), None));
        assert_eq!(schedule.starts()[0].state, StartState::Starting);
        // A file that couldn't be copied asks before the command runs.
        let other = schedule.set_up(None, request("/p"), made(""), Some("copy"), 12.0);
        assert_eq!(
            schedule.start(&other).unwrap().state,
            StartState::SetupFailed
        );
        // Cancel while it runs: its end finds no row.
        let third = schedule.set_up(None, request("/p"), made("npm ci"), None, 13.0);
        assert!(schedule.cancel(&third));
        assert!(!schedule.setup_ended(&third, Some(0), None));
    }

    #[test]
    fn a_start_long_past_its_time_asks_instead() {
        let mut schedule = Schedule::default();
        let id = schedule.add(request("/p"), 1_000.0, false, 0.0).unwrap();
        // The computer slept from before the time until well after it.
        let due = schedule.step(&[], 1_000.0 + GRACE + 1.0);
        assert!(due.starts.is_empty());
        assert_eq!(schedule.starts()[0].state, StartState::Missed);
        // Start now still starts it; Skip drops it.
        assert!(schedule.take_now(&id).is_some());
        schedule.started(&id, Some("unavailable".into()));
        assert_eq!(schedule.starts()[0].state, StartState::Failed);
        assert_eq!(schedule.starts()[0].reason.as_deref(), Some("unavailable"));
        assert!(schedule.cancel(&id));
        assert!(schedule.starts().is_empty());
    }

    #[test]
    fn a_start_just_past_its_time_still_goes() {
        let mut schedule = Schedule::default();
        schedule.add(request("/p"), 1_000.0, false, 0.0);
        assert_eq!(schedule.step(&[], 1_000.0 + GRACE - 1.0).starts.len(), 1);
    }

    #[test]
    fn editing_a_missed_start_waits_again() {
        let mut schedule = Schedule::default();
        let id = schedule.add(request("/p"), 10.0, false, 0.0).unwrap();
        schedule.step(&[], 10.0 + GRACE * 2.0);
        assert!(schedule.update(&id, 5_000.0, false, "  new words "));
        let start = schedule.start(&id).unwrap();
        assert_eq!(start.state, StartState::Waiting);
        assert_eq!(start.request.prompt, "new words");
        assert_eq!(start.at, 5_000.0);
    }

    #[test]
    fn starts_and_prompts_survive_a_restart() {
        let path = temp_file("restart");
        let mut schedule = Schedule::load(path.clone());
        let waiting = schedule.add(request("/p"), 10_000.0, false, 0.0).unwrap();
        let going = schedule.add(request("/q"), 5.0, false, 0.0).unwrap();
        schedule.step(&[], 6.0);
        let live = session("s1", SessionPhase::Generating);
        let queued = schedule.queue(&live, "then lint", 6.0).unwrap();
        drop(schedule);

        let back = Schedule::load(path.clone());
        assert_eq!(back.start(&waiting).unwrap().state, StartState::Waiting);
        // Openbar quit while it started: ask, don't start it twice.
        assert_eq!(back.start(&going).unwrap().state, StartState::Missed);
        assert_eq!(back.prompts()[0].id, queued);
        assert_eq!(back.prompts()[0].text, "then lint");
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn an_unreadable_file_starts_empty() {
        let path = temp_file("garbage");
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, b"{ not json").unwrap();
        let schedule = Schedule::load(path.clone());
        assert!(schedule.starts().is_empty() && schedule.prompts().is_empty());
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn a_queued_prompt_waits_for_the_turn_to_end() {
        let mut schedule = Schedule::default();
        let mut s = session("s1", SessionPhase::Generating);
        let id = schedule.queue(&s, "now the docs", 0.0).unwrap();
        assert!(schedule.step(&[s.clone()], 1.0).prompts.is_empty());
        s.phase = SessionPhase::Finished;
        let due = schedule.step(std::slice::from_ref(&s), 2.0);
        assert_eq!(
            due.prompts,
            vec![(id.clone(), "s1".into(), "now the docs".into())]
        );
        schedule.sent(&id, None, 2.0);
        assert!(schedule.prompts().is_empty());
    }

    #[test]
    fn a_queued_prompt_waits_past_a_permission_or_question() {
        let mut schedule = Schedule::default();
        let mut s = session("s1", SessionPhase::WaitingPermission);
        schedule.queue(&s, "next", 0.0);
        assert!(schedule.step(&[s.clone()], 1.0).prompts.is_empty());
        s.phase = SessionPhase::WaitingInput;
        assert!(schedule.step(&[s.clone()], 2.0).prompts.is_empty());
        // A dialog over an ended turn still waits.
        s.phase = SessionPhase::Idle;
        s.waiting_for = Some("dialog".into());
        assert!(schedule.step(&[s.clone()], 3.0).prompts.is_empty());
        s.waiting_for = None;
        // A limit stop is not an end: the words would only meet the limit.
        s.phase = SessionPhase::Limited;
        assert!(schedule.step(&[s.clone()], 4.0).prompts.is_empty());
        s.phase = SessionPhase::Idle;
        assert_eq!(schedule.step(&[s], 5.0).prompts.len(), 1);
    }

    #[test]
    fn several_go_one_turn_apart_in_order() {
        let mut schedule = Schedule::default();
        let mut s = session("s1", SessionPhase::Generating);
        let first = schedule.queue(&s, "one", 0.0).unwrap();
        let second = schedule.queue(&s, "two", 0.0).unwrap();
        s.phase = SessionPhase::Finished;
        let due = schedule.step(std::slice::from_ref(&s), 10.0);
        assert_eq!(due.prompts.len(), 1, "one per turn");
        assert_eq!(due.prompts[0].0, first);
        schedule.sent(&first, None, 10.0);
        // The turn "one" began hasn't shown yet: "two" waits.
        assert!(schedule.step(&[s.clone()], 11.0).prompts.is_empty());
        s.phase = SessionPhase::Generating;
        s.turn_started = Some(11.0);
        assert!(schedule.step(&[s.clone()], 12.0).prompts.is_empty());
        s.phase = SessionPhase::Finished;
        let due = schedule.step(std::slice::from_ref(&s), 30.0);
        assert_eq!(due.prompts[0].0, second);
    }

    #[test]
    fn the_next_goes_anyway_when_no_turn_ever_shows() {
        let mut schedule = Schedule::default();
        let mut s = session("s1", SessionPhase::Idle);
        let first = schedule.queue(&s, "one", 0.0).unwrap();
        schedule.queue(&s, "two", 0.0);
        s.turn_started = None;
        schedule.step(std::slice::from_ref(&s), 1.0);
        schedule.sent(&first, None, 1.0);
        assert!(
            schedule
                .step(&[s.clone()], 1.0 + TURN_SHOWS_WITHIN - 1.0)
                .prompts
                .is_empty()
        );
        assert_eq!(
            schedule
                .step(&[s], 1.0 + TURN_SHOWS_WITHIN + 1.0)
                .prompts
                .len(),
            1
        );
    }

    #[test]
    fn a_prompt_for_an_ended_session_is_kept_unsent() {
        let mut schedule = Schedule::default();
        let mut s = session("s1", SessionPhase::Generating);
        let id = schedule.queue(&s, "keep me", 0.0).unwrap();
        schedule.step(std::slice::from_ref(&s), 1.0);
        // Closed: gone from the list. A moment's absence isn't an end yet.
        assert!(schedule.step(&[], 2.0).prompts.is_empty());
        assert_eq!(schedule.prompts()[0].state, PromptState::Waiting);
        schedule.step(&[], 1.0 + MISSING_FOR + 1.0);
        let kept = &schedule.prompts()[0];
        assert_eq!(
            (kept.id.as_str(), kept.state),
            (id.as_str(), PromptState::Unsent)
        );
        assert_eq!(kept.reason.as_deref(), Some("ended"));
        assert_eq!(kept.project, "shop");
        assert_eq!(kept.text, "keep me");
        // Never sent by itself afterwards, even if a session with that id comes back.
        s.phase = SessionPhase::Idle;
        assert!(schedule.step(&[s], 100.0).prompts.is_empty());
        assert!(schedule.remove(&id));
    }

    #[test]
    fn a_resting_session_nothing_can_be_typed_into_leaves_it_unsent() {
        let mut schedule = Schedule::default();
        let mut s = session("s1", SessionPhase::Generating);
        schedule.queue(&s, "keep me", 0.0);
        // Working and not reachable yet: still waits, however long.
        s.accepts_replies = false;
        schedule.step(std::slice::from_ref(&s), 1.0);
        schedule.step(std::slice::from_ref(&s), 100.0);
        assert_eq!(schedule.prompts()[0].state, PromptState::Waiting);
        // At rest and still not reachable: a moment's grace, then unsent.
        s.phase = SessionPhase::Finished;
        assert!(
            schedule
                .step(std::slice::from_ref(&s), 110.0)
                .prompts
                .is_empty()
        );
        assert_eq!(schedule.prompts()[0].state, PromptState::Waiting);
        schedule.step(std::slice::from_ref(&s), 100.0 + MISSING_FOR + 1.0);
        let kept = &schedule.prompts()[0];
        assert_eq!(kept.state, PromptState::Unsent);
        assert_eq!(kept.reason.as_deref(), Some("unreachable"));
    }

    #[test]
    fn the_next_waits_while_one_is_still_on_its_way() {
        let mut schedule = Schedule::default();
        let s = session("s1", SessionPhase::Finished);
        let a = schedule.queue(&s, "one", 0.0).unwrap();
        schedule.queue(&s, "two", 0.0);
        assert_eq!(
            schedule.step(std::slice::from_ref(&s), 10.0).prompts.len(),
            1
        );
        // Another publish before the reply returned: the session still looks done.
        assert!(
            schedule
                .step(std::slice::from_ref(&s), 10.5)
                .prompts
                .is_empty()
        );
        // The reply returns once its turn began, a moment after the send, as
        // Codex's does.
        schedule.sent(&a, None, 12.0);
        let mut working = s.clone();
        working.phase = SessionPhase::Generating;
        working.turn_started = Some(10.04);
        assert!(
            schedule
                .step(std::slice::from_ref(&working), 13.0)
                .prompts
                .is_empty()
        );
        let mut done = working.clone();
        done.phase = SessionPhase::Finished;
        assert_eq!(schedule.step(&[done], 20.0).prompts.len(), 1);
    }

    #[test]
    fn a_session_marked_ended_leaves_its_prompt_unsent_at_once() {
        let mut schedule = Schedule::default();
        let mut s = session("s1", SessionPhase::Generating);
        schedule.queue(&s, "keep me", 0.0);
        s.phase = SessionPhase::Finished;
        s.ended = Some(1.0);
        assert!(schedule.step(&[s], 1.0).prompts.is_empty());
        assert_eq!(schedule.prompts()[0].state, PromptState::Unsent);
    }

    #[test]
    fn after_a_restart_a_queued_prompt_waits_for_its_session_to_be_found() {
        let path = temp_file("found-again");
        let mut schedule = Schedule::load(path.clone());
        let mut s = session("s1", SessionPhase::Generating);
        schedule.queue(&s, "after the restart", 0.0);
        drop(schedule);
        let mut back = Schedule::load(path.clone());
        // Openbar just started: the list doesn't have the session yet.
        assert!(back.step(&[], 1_000.0).prompts.is_empty());
        assert!(back.step(&[], 1_010.0).prompts.is_empty());
        assert_eq!(back.prompts()[0].state, PromptState::Waiting);
        // Found again, its turn ends: the prompt goes.
        s.phase = SessionPhase::Finished;
        assert_eq!(back.step(&[s], 1_012.0).prompts.len(), 1);
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn a_refused_reply_is_unsent_and_a_busy_one_waits_again() {
        let mut schedule = Schedule::default();
        let s = session("s1", SessionPhase::Idle);
        let a = schedule.queue(&s, "a", 0.0).unwrap();
        schedule.step(std::slice::from_ref(&s), 1.0);
        schedule.sent(&a, Some("waiting"), 1.0);
        assert_eq!(schedule.prompts()[0].state, PromptState::Waiting);
        schedule.step(std::slice::from_ref(&s), 2.0);
        schedule.sent(&a, Some("unreachable"), 2.0);
        assert_eq!(schedule.prompts()[0].state, PromptState::Unsent);
        assert_eq!(schedule.prompts()[0].reason.as_deref(), Some("unreachable"));
    }

    #[test]
    fn edits_and_removals_wait_for_a_send_under_way() {
        let mut schedule = Schedule::default();
        let s = session("s1", SessionPhase::Idle);
        let id = schedule.queue(&s, "a", 0.0).unwrap();
        assert!(schedule.edit(&id, "b"));
        assert!(!schedule.edit(&id, "   "), "an empty edit is refused");
        assert_eq!(schedule.prompts()[0].text, "b");
        schedule.step(&[s], 1.0);
        assert!(!schedule.edit(&id, "c"));
        assert!(!schedule.remove(&id));
    }

    #[test]
    fn empty_prompts_are_not_queued() {
        let mut schedule = Schedule::default();
        let s = session("s1", SessionPhase::Generating);
        assert!(schedule.queue(&s, "  \n ", 0.0).is_none());
    }

    #[test]
    fn a_background_command_left_running_is_an_ended_turn() {
        let s = session("s1", SessionPhase::Background);
        assert!(turn_ended(&s));
        let mut no_replies = session("s2", SessionPhase::Idle);
        no_replies.accepts_replies = false;
        assert!(!turn_ended(&no_replies));
    }

    #[test]
    fn project_names_come_from_either_separator() {
        assert_eq!(project_of("C:\\Users\\a\\shop"), "shop");
        assert_eq!(project_of("/home/a/api/"), "api");
        assert_eq!(project_of("/"), "/");
    }
}
