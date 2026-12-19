// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! What a session does on the way, in its own thread on the phone: the
//! tools it runs between its words, a line each, in a quiet message that is
//! edited as they go. Words the agent writes close the message, and the
//! steps after them start one below the words, so the thread reads in the
//! order things happened. Without network or state of the bridge's, so the
//! Mac's `PhoneSteps` and this follow the same "steps" cases of
//! `phone_cases.json`.

use std::collections::HashSet;

use super::messages;
use crate::sessions::models::{Time, ToolUse};

/// The most steps one message lists; the next go in a message of their own.
pub const STEPS_PER_MESSAGE: usize = 10;
/// The message that takes the next steps is edited at most this often, in
/// seconds, and goes no sooner than this after its first step started: a
/// session's words come from its transcript, which can lag the hook that told
/// of the tool, and words written before the step belong above it.
pub const STEPS_EVERY: f64 = 3.0;

/// One session's steps in its thread.
#[derive(Debug, Default)]
pub struct Steps {
    /// The turn they're of: a new one leaves the last one's messages as they are.
    turn: Option<Time>,
    /// The tools listed already, or let go (they ran while nothing was sent).
    listed: HashSet<String>,
    /// The messages that may still change, oldest first; the last one takes
    /// the next steps while it's open.
    messages: Vec<StepsMessage>,
    next: u64,
}

#[derive(Debug)]
struct StepsMessage {
    serial: u64,
    steps: Vec<Step>,
    /// It takes the next steps.
    open: bool,
    /// Its message, once sent; `asked`: its sending is on its way.
    message: Option<i64>,
    asked: bool,
    /// What the phone shows of it, the steps that shows, and when that
    /// last changed.
    shown: String,
    shown_steps: Vec<String>,
    edited_at: Time,
    /// It stays as it is from here on, after one last edit.
    done: bool,
    /// Words written before all its steps came after it: it goes.
    gone: bool,
}

#[derive(Clone, Debug)]
struct Step {
    id: String,
    started: Time,
    line: String,
}

/// A call the steps owe the phone.
#[derive(Clone, Debug, PartialEq)]
pub enum StepsAction {
    /// A new message in the session's thread; `sent` gets its number.
    Send {
        serial: u64,
        text: String,
    },
    Edit {
        message: i64,
        text: String,
    },
    Delete {
        message: i64,
    },
}

impl StepsMessage {
    fn text(&self) -> String {
        self.steps
            .iter()
            .map(|s| s.line.as_str())
            .collect::<Vec<_>>()
            .join("\n")
    }

    fn ids(&self) -> Vec<String> {
        self.steps.iter().map(|s| s.id.clone()).collect()
    }
}

/// A tool's line.
fn line(tool: &ToolUse) -> String {
    messages::step(
        &tool.name,
        tool.summary.as_deref(),
        tool.is_running(),
        tool.failed,
    )
}

impl Steps {
    /// The turn under way: one that isn't the last one's leaves its messages as they are.
    pub fn turn(&mut self, turn: Option<Time>) {
        if self.turn != turn {
            self.finish();
            self.turn = turn;
        }
    }

    /// Redraws what the messages list, and lists the tools of `timeline` not
    /// listed yet that started at or after `since` (and by `until`), oldest
    /// first.
    pub fn list(&mut self, timeline: &[ToolUse], since: Time, until: Option<Time>) {
        for message in self.messages.iter_mut().filter(|m| !m.done) {
            for step in &mut message.steps {
                if let Some(tool) = timeline.iter().find(|t| t.id == step.id) {
                    step.line = line(tool);
                }
            }
        }
        let mut new: Vec<&ToolUse> = timeline
            .iter()
            .filter(|t| {
                !self.listed.contains(&t.id)
                    && t.started >= since
                    && until.is_none_or(|until| t.started <= until)
            })
            .collect();
        new.sort_by(|a, b| a.started.total_cmp(&b.started));
        for tool in new {
            self.listed.insert(tool.id.clone());
            self.add(Step {
                id: tool.id.clone(),
                started: tool.started,
                line: line(tool),
            });
        }
        // A tool off the timeline never comes back to it.
        self.listed
            .retain(|id| timeline.iter().any(|tool| &tool.id == id));
    }

    fn add(&mut self, step: Step) {
        if let Some(open) = self
            .messages
            .last_mut()
            .filter(|m| m.open && m.steps.len() < STEPS_PER_MESSAGE)
        {
            open.steps.push(step);
            return;
        }
        if let Some(full) = self.messages.last_mut() {
            full.open = false;
        }
        self.next += 1;
        self.messages.push(StepsMessage {
            serial: self.next,
            steps: vec![step],
            open: true,
            message: None,
            asked: false,
            shown: String::new(),
            shown_steps: Vec::new(),
            edited_at: 0.0,
            done: false,
            gone: false,
        });
    }

    /// The agent's words, written at `at`, go next: the open message takes
    /// no more, and its steps that started after them go below them.
    pub fn close(&mut self, at: Time) {
        let Some(open) = self.messages.last_mut().filter(|m| m.open) else {
            return;
        };
        open.open = false;
        let (before, after): (Vec<Step>, Vec<Step>) = std::mem::take(&mut open.steps)
            .into_iter()
            .partition(|s| s.started <= at);
        open.steps = before;
        if open.steps.is_empty() {
            open.gone = true;
            open.done = true;
        }
        for step in after {
            self.add(step);
        }
    }

    /// The turn ended, or the person is back: the messages stay as they
    /// are after one last edit, and the next steps start a new one.
    pub fn finish(&mut self) {
        for message in &mut self.messages {
            message.open = false;
            message.done = true;
        }
    }

    /// Nothing goes now: the tools on the timeline never come, nor do the
    /// steps the phone doesn't show yet. A message that went keeps the steps
    /// it shows, and says once how they ended.
    pub fn skip(&mut self, timeline: &[ToolUse]) {
        self.list(timeline, Time::INFINITY, None);
        self.messages.retain_mut(|m| {
            if !m.asked {
                return false;
            }
            let shown = &m.shown_steps;
            m.steps.retain(|step| shown.contains(&step.id));
            if m.steps.is_empty() {
                m.gone = true;
            }
            true
        });
        self.finish();
        self.listed
            .extend(timeline.iter().map(|tool| tool.id.clone()));
    }

    /// What the phone is owed now: new messages sent (the open one once its
    /// first step is `STEPS_EVERY` old), changed ones edited (the open one at
    /// most once every `STEPS_EVERY`, the others at once), emptied ones
    /// deleted. Then when the next is due, if one waits.
    pub fn flush(&mut self, now: Time) -> (Vec<StepsAction>, Option<Time>) {
        self.flush_some(now, true)
    }

    /// What goes above words about to go: as `flush`, but the open message,
    /// which takes the steps after the words, waits to go below them.
    pub fn flush_above(&mut self, now: Time) -> (Vec<StepsAction>, Option<Time>) {
        self.flush_some(now, false)
    }

    fn flush_some(&mut self, now: Time, open_too: bool) -> (Vec<StepsAction>, Option<Time>) {
        let mut actions = Vec::new();
        let mut due: Option<Time> = None;
        self.messages.retain_mut(|m| {
            if m.open && !m.done && !open_too {
                return true;
            }
            let text = m.text();
            let Some(message) = m.message else {
                if m.gone || m.steps.is_empty() {
                    // On its way: deleted once it's there.
                    return m.asked;
                }
                if !m.asked {
                    let first = m.steps.iter().map(|step| step.started).fold(now, Time::min);
                    let at = first + STEPS_EVERY;
                    if m.open && !m.done && at > now {
                        due = Some(due.map_or(at, |d| d.min(at)));
                        return true;
                    }
                    m.asked = true;
                    m.shown = text.clone();
                    m.shown_steps = m.ids();
                    m.edited_at = now;
                    actions.push(StepsAction::Send {
                        serial: m.serial,
                        text,
                    });
                }
                return true;
            };
            if m.gone {
                actions.push(StepsAction::Delete { message });
                return false;
            }
            if text != m.shown {
                let at = m.edited_at + STEPS_EVERY;
                if m.open && !m.done && at > now {
                    due = Some(due.map_or(at, |d| d.min(at)));
                    return true;
                }
                m.shown = text.clone();
                m.shown_steps = m.ids();
                m.edited_at = now;
                actions.push(StepsAction::Edit { message, text });
            }
            !m.done
        });
        (actions, due)
    }

    /// A message's sending answered: its message, or none when it didn't
    /// go (its steps stay listed; the next go in a new message).
    pub fn sent(&mut self, serial: u64, message: Option<i64>) {
        let Some(index) = self.messages.iter().position(|m| m.serial == serial) else {
            return;
        };
        match message {
            Some(id) => self.messages[index].message = Some(id),
            None => {
                self.messages.remove(index);
            }
        }
    }

    /// Nothing more to send or edit.
    #[cfg(test)]
    pub fn is_idle(&self) -> bool {
        self.messages.is_empty()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn cases() -> Value {
        serde_json::from_str(include_str!("phone_cases.json")).unwrap()
    }

    fn tool(json: &Value) -> ToolUse {
        let repeat = json["repeat"].as_u64().unwrap_or(1) as usize;
        let mut tool = ToolUse::new(
            json["id"].as_str().unwrap_or("t"),
            json["name"].as_str().unwrap_or("Bash"),
            json["summary"].as_str().map(|s| s.repeat(repeat)),
            json["started"].as_f64().unwrap_or(0.0),
        );
        tool.finished = json["finished"].as_f64();
        tool.failed = json["failed"].as_bool().unwrap_or(false);
        tool
    }

    fn action(json: &Value) -> StepsAction {
        let text = || json["text"].as_str().unwrap_or("").to_owned();
        match json["do"].as_str() {
            Some("send") => StepsAction::Send {
                serial: json["serial"].as_u64().unwrap(),
                text: text(),
            },
            Some("edit") => StepsAction::Edit {
                message: json["message"].as_i64().unwrap(),
                text: text(),
            },
            Some("delete") => StepsAction::Delete {
                message: json["message"].as_i64().unwrap(),
            },
            other => panic!("no action {other:?}"),
        }
    }

    #[test]
    fn a_steps_line_follows_the_shared_cases() {
        let cases = cases();
        let lines = cases["steps"]["lines"].as_array().unwrap();
        assert!(!lines.is_empty());
        for item in lines {
            let t = tool(&item["tool"]);
            assert_eq!(
                line(&t),
                item["expect"].as_str().unwrap(),
                "{}",
                item["name"]
            );
        }
    }

    /// Each case is what happens, one thing after another: the timeline as
    /// it stands, the agent's words, the turn's end, a message sent, and
    /// what the phone is owed at a moment.
    #[test]
    fn steps_follow_the_shared_cases() {
        let cases = cases();
        let runs = cases["steps"]["runs"].as_array().unwrap();
        assert!(runs.len() >= 5);
        for run in runs {
            let name = run["name"].as_str().unwrap();
            let mut steps = Steps::default();
            let mut timeline: Vec<ToolUse> = Vec::new();
            for (index, event) in run["events"].as_array().unwrap().iter().enumerate() {
                let at = format!("{name}, event {index}");
                if let Some(tools) = event["tools"].as_array() {
                    timeline = tools.iter().map(tool).collect();
                    let since = event["since"].as_f64().unwrap_or(0.0);
                    steps.list(&timeline, since, event["until"].as_f64());
                }
                if let Some(turn) = event.get("turn") {
                    steps.turn(turn.as_f64());
                }
                if let Some(words) = event["words"].as_f64() {
                    steps.list(
                        &timeline,
                        event["since"].as_f64().unwrap_or(0.0),
                        Some(words),
                    );
                    steps.close(words);
                }
                if event["finish"].as_bool() == Some(true) {
                    steps.finish();
                }
                if event["skip"].as_bool() == Some(true) {
                    steps.skip(&timeline);
                }
                if let Some(serial) = event["sent"].as_u64() {
                    steps.sent(serial, event["message"].as_i64());
                }
                let flushed = match (event["flush"].as_f64(), event["above"].as_f64()) {
                    (Some(now), _) => Some(steps.flush(now)),
                    (None, Some(now)) => Some(steps.flush_above(now)),
                    (None, None) => None,
                };
                if let Some((actions, due)) = flushed {
                    let expect: Vec<StepsAction> = event["expect"]
                        .as_array()
                        .unwrap()
                        .iter()
                        .map(action)
                        .collect();
                    assert_eq!(actions, expect, "{at}");
                    assert_eq!(due, event["due"].as_f64(), "{at}: due");
                }
                if let Some(idle) = event["idle"].as_bool() {
                    assert_eq!(steps.is_idle(), idle, "{at}: idle");
                }
            }
        }
    }
}
