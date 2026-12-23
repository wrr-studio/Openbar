// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Finishing a session's work from the phone (#618): the island's steps as
//! plain messages in the session's thread, each with the buttons of its next
//! step. A button goes once it is used, here or on the computer, and what it
//! did is told in the same thread. `PhoneFinishing.swift` on the Mac.

use super::super::diff;
use super::super::messages::{self, Action, Button, escape};
use super::*;
use crate::sessions::finish::{CheckState, Look, Opened, Pr, Problem, Status as Work, Step};

/// What a button of a step does.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Take {
    SeeChanges,
    /// Shows the message and the files first; `true` opens the draft too.
    Commit(bool),
    CommitNow(bool),
    /// Pushes, and opens the draft where there is none.
    OpenPr,
    ShowLog,
    /// Shows what the agent would get first.
    Fix,
    FixNow,
    CleanUp,
    /// `true` with changes nobody committed.
    CleanUpNow(bool),
    Keep,
    Cancel,
}

/// A session's step as the phone shows it.
pub(super) struct Finishing {
    /// Which look or tap it is from: one that ends later than a newer is dropped.
    serial: u64,
    work: Work,
    message: Option<i64>,
    numbers: Vec<u64>,
    /// A button was tapped and is at work.
    busy: bool,
    /// When GitHub is asked again, while its checks run.
    look_at: Option<f64>,
    /// What "Send" gives the agent, as it was shown.
    prompt: String,
}

impl Finishing {
    pub(super) fn numbers(&self) -> impl Iterator<Item = u64> + '_ {
        self.numbers.iter().copied()
    }
}

/// Why a session's step is read.
#[derive(Clone, Copy, PartialEq)]
pub(super) enum Why {
    TurnEnded,
    Checks,
    /// A button here did something.
    Acted,
    /// A step was taken on the computer or through the other bot.
    Elsewhere,
}

const FOLLOW: f64 = 31.0;
const FILES_SHOWN: usize = 10;

// MARK: Words

fn button(title: &str, take: Take) -> Button {
    Button {
        title: title.to_owned(),
        action: Action::Finish(take),
    }
}

fn count(n: usize, one: &str, many: &str) -> String {
    format!("{n} {}", if n == 1 { one } else { many })
}

/// A long text's end, where a log says what went wrong.
fn end_of(text: &str, most: usize) -> String {
    let over = text.chars().count().saturating_sub(most);
    text.chars().skip(over).collect()
}

fn link(pr: &Pr) -> String {
    let words = if pr.draft { "Draft PR" } else { "PR" };
    format!(
        "<a href=\"{}\">{words} #{}</a>",
        escape(&pr.url).replace('"', "&quot;"),
        pr.number
    )
}

/// The first commit message: the session's name on one line.
pub(super) fn first_message(name: &str) -> String {
    let line = name.split_whitespace().collect::<Vec<_>>().join(" ");
    if line.chars().count() <= 72 {
        return line;
    }
    let cut: String = line.chars().take(71).collect();
    format!("{}…", cut.trim_end())
}

fn picked(work: &Work) -> Vec<String> {
    work.files
        .iter()
        .filter(|f| f.touched)
        .map(|f| f.path.clone())
        .collect()
}

/// What a step looks like on the phone: the same words are not sent twice.
fn mark(work: &Work) -> String {
    let checks = work.pr.as_ref().map(|pr| {
        let state = match (pr.broken(), pr.running()) {
            (Some(check), _) => check.name.clone(),
            (None, running) => running.to_string(),
        };
        format!("{}:{}:{state}", pr.number, pr.checks.len())
    });
    format!(
        "{:?}:{}:{}:{checks:?}",
        work.step, work.head, work.file_count
    )
}

/// The message about a step, with its buttons; None for one the phone has
/// nothing to do about.
pub(super) fn step_message(
    work: &Work,
    agent: &str,
    replies: bool,
    hide: bool,
) -> Option<(String, Vec<Vec<Button>>)> {
    let branch = work.branch.as_deref().map_or_else(
        || "no branch".to_owned(),
        |b| format!("<code>{}</code>", escape(b)),
    );
    let pr = work.pr.as_ref();
    let clean = |rows: &mut Vec<Vec<Button>>| {
        if work.worktree {
            rows.push(vec![button("Clean up", Take::CleanUp)]);
        }
    };
    match work.step {
        Step::Commit if work.merging => None,
        Step::Commit => {
            let files = count(work.file_count, "file", "files");
            let are = if work.file_count == 1 { "is" } else { "are" };
            let mut text = format!("{files} on {branch} {are} not committed.");
            let see = button("See changes", Take::SeeChanges);
            let mut rows = Vec::new();
            if picked(work).is_empty() {
                text.push_str(
                    " None of them is known to be this session’s, so pick them on the computer.",
                );
                if hide {
                    return None;
                }
                rows.push(vec![see]);
            } else {
                let mut row = Vec::new();
                if !hide {
                    row.push(see);
                }
                row.push(button("Commit", Take::Commit(false)));
                rows.push(row);
                if work.host != crate::sessions::finish::Host::None {
                    let title = if pr.is_some() {
                        "Commit and push"
                    } else {
                        "Commit and open PR"
                    };
                    rows.push(vec![button(title, Take::Commit(true))]);
                }
            }
            Some((text, rows))
        }
        // Pushed where its pull request can't be followed: done from here.
        Step::OpenPr if work.unpushed == 0 && !work.follows => None,
        Step::OpenPr => {
            let commits = count(work.ahead, "commit", "commits");
            let are = if work.ahead == 1 { "is" } else { "are" };
            let title = if work.follows {
                "Open draft PR"
            } else {
                "Push branch"
            };
            let mut text = format!("{commits} on {branch} {are} not in a PR.");
            if let Some(idea) = work.branch_idea.as_ref().filter(|_| work.needs_branch) {
                text.push_str(&format!(
                    " It goes on a new branch, <code>{}</code>.",
                    escape(idea)
                ));
            }
            Some((text, vec![vec![button(title, Take::OpenPr)]]))
        }
        Step::Push => {
            let commits = count(work.unpushed, "commit", "commits");
            let are = if work.unpushed == 1 { "is" } else { "are" };
            Some((
                format!("{commits} on {branch} {are} not pushed to {}.", link(pr?)),
                vec![vec![button("Push", Take::OpenPr)]],
            ))
        }
        Step::Open => {
            let pr = pr?;
            let mut rows = Vec::new();
            let text = if let Some(check) = pr.broken() {
                let name = escape(&check.name);
                if check.state == CheckState::Cancelled {
                    format!("{name} was cancelled on {}.", link(pr))
                } else {
                    if check.log && !hide {
                        rows.push(vec![button("Show log", Take::ShowLog)]);
                    }
                    if replies {
                        rows.push(vec![button(&format!("Let {agent} fix it"), Take::Fix)]);
                    }
                    format!("{name} failed on {}.", link(pr))
                }
            } else if pr.running() {
                format!("{} is open. Checks are running.", link(pr))
            } else if pr.checks.is_empty() {
                clean(&mut rows);
                format!("{} is open. It has no checks.", link(pr))
            } else {
                clean(&mut rows);
                format!("All checks passed on {}.", link(pr))
            };
            Some((text, rows))
        }
        Step::Merged => Some((
            format!(
                "{} is merged. Remove the worktree and its branch?",
                link(pr?)
            ),
            vec![vec![
                button("Keep", Take::Keep),
                button("Clean up", Take::CleanUpNow(false)),
            ]],
        )),
        Step::Checking => None,
    }
}

/// The message and the files a commit would have, before it is made.
fn commit_question(work: &Work, name: &str, with_pr: bool, hide: bool) -> String {
    let files = picked(work);
    let mut lines = vec![format!(
        "Commit {} with this message?",
        count(files.len(), "file", "files")
    )];
    if let Some(idea) = work.branch_idea.as_ref().filter(|_| work.needs_branch) {
        lines[0].push_str(&format!(
            " It goes on a new branch, <code>{}</code>.",
            escape(idea)
        ));
    }
    if with_pr {
        lines[0].push_str(" The branch is pushed after it.");
    }
    lines.push(format!("<pre>{}</pre>", escape(&first_message(name))));
    if !hide {
        lines.extend(
            files
                .iter()
                .take(FILES_SHOWN)
                .map(|f| format!("• {}", escape(&diff::shortened(f)))),
        );
        if files.len() > FILES_SHOWN {
            lines.push(format!("… and {} more", files.len() - FILES_SHOWN));
        }
    }
    let rest = work.file_count - files.len();
    if rest > 0 {
        lines.push(format!(
            "{} the session didn’t change stay as they are.",
            count(rest, "file", "files")
        ));
    }
    lines.join("\n")
}

fn said(problem: &Problem) -> String {
    let words = match problem {
        Problem::Busy => "That is already being done.",
        Problem::Moved => "The branch changed meanwhile, so nothing was done.",
        Problem::Working => "The agent is working again, so nothing was done.",
        Problem::Merging => "A merge or rebase is under way. Finish it on the computer first.",
        Problem::EmptyMessage => "The commit needs a message.",
        Problem::NothingPicked => "There is nothing of this session’s to commit.",
        Problem::NeedsBranch | Problem::BadBranch => {
            "It needs a new branch. Name one on the computer."
        }
        Problem::BranchTaken => {
            "A branch with that name already exists. Name another on the computer."
        }
        Problem::Identity => {
            "Git doesn’t know your name and email yet. Set them on the computer first."
        }
        Problem::Hook { .. } => {
            "A git hook refused it. Look at what it says in Openbar on the computer."
        }
        Problem::Rejected => {
            "The push was rejected: the remote branch has commits this computer doesn’t. Pull them first."
        }
        Problem::DefaultBranch => "Openbar doesn’t push to the default branch.",
        Problem::NoRemote => "This repository has no remote to push to.",
        Problem::Network => "Couldn’t reach the remote from the computer.",
        Problem::SignedOut => "The computer is signed out of the remote. Sign in there first.",
        Problem::Limited => "GitHub asked for a pause. Try again in a few minutes.",
        Problem::NotMerged => "The PR isn’t merged with everything in this worktree.",
        Problem::Unsaved => "This worktree has unsaved changes.",
        Problem::NoLog => "This check has no log to read here.",
        Problem::Failed { .. } => "That didn’t work. Look at it on the computer.",
    };
    words.to_owned()
}

fn fix_prompt(work: &Work, log: Option<&str>) -> String {
    let Some((pr, check)) = work.pr.as_ref().and_then(|pr| Some((pr, pr.broken()?))) else {
        return String::new();
    };
    // A reply holds 4000 characters.
    let rest = log.map_or_else(|| pr.url.clone(), |log| end_of(log, 3500));
    format!(
        "The check “{}” failed on the pull request. Fix what it found:\n\n{rest}",
        check.name
    )
}

// MARK: The bridge

impl Bridge {
    /// Reads where a session's work is and tells it, on a thread of its own:
    /// git and GitHub take a while.
    pub(super) fn finish_look(&self, session: String, why: Why) {
        let me = self.me.clone();
        thread::spawn(move || {
            if let Some(me) = me.upgrade() {
                me.finish_read(&session, why);
            }
        });
    }

    fn finish_read(&self, session: &str, why: Why) {
        let serial = {
            let mut state = self.state.lock().unwrap();
            if !state.active() {
                return;
            }
            state.finish_serial += 1;
            let serial = state.finish_serial;
            if let Some(entry) = state.finishing.get_mut(session) {
                if entry.busy && why != Why::Acted {
                    return;
                }
                entry.serial = serial;
            }
            serial
        };
        let look = if why == Why::Elsewhere {
            Look::Here
        } else {
            Look::Online
        };
        let work = self.host.finish_status(session, look);
        let mut state = self.state.lock().unwrap();
        if !state.active() {
            return;
        }
        let known = state.finishing.get(session);
        if known.is_some_and(|e| e.serial != serial) {
            return;
        }
        let same = known
            .zip(work.as_ref())
            .is_some_and(|(e, w)| mark(&e.work) == mark(w));
        let running = work
            .as_ref()
            .is_some_and(|w| w.step == Step::Open && w.pr.as_ref().is_some_and(Pr::running));
        if same && why != Why::Acted {
            if why == Why::Checks && running {
                let at = self.host.now() + FOLLOW;
                state.finishing.get_mut(session).unwrap().look_at = Some(at);
                resync_by(&mut state, at);
            }
            return;
        }
        self.finish_retire(&mut state, session);
        // Done at the computer, the person is there: no news for the phone.
        let Some(work) = work.filter(|_| why != Why::Elsewhere) else {
            return;
        };
        let Some(about) = state.sessions.iter().find(|s| s.id == session).cloned() else {
            return;
        };
        let agent = messages::agent_name(about.provider);
        let Some((text, rows)) = step_message(
            &work,
            agent,
            about.accepts_replies,
            state.settings.hide_code,
        ) else {
            return;
        };
        let look_at = running.then(|| self.host.now() + FOLLOW);
        if let Some(at) = look_at {
            resync_by(&mut state, at);
        }
        state.finishing.insert(
            session.to_owned(),
            Finishing {
                serial,
                work,
                message: None,
                numbers: Vec::new(),
                busy: false,
                look_at,
                prompt: String::new(),
            },
        );
        drop(state);
        self.finish_send(session, serial, &text, &rows);
    }

    /// Sends a step's message with its buttons, in the session's place.
    fn finish_send(&self, session: &str, serial: u64, text: &str, rows: &[Vec<Button>]) {
        let (transport, chat, keyboard, name) = {
            let mut state = self.state.lock().unwrap();
            let (Some(transport), Some(link)) = (state.transport.clone(), state.link.clone())
            else {
                return;
            };
            if state
                .finishing
                .get(session)
                .is_none_or(|e| e.serial != serial)
            {
                return;
            }
            let (keyboard, numbers) = self.numbered(&mut state, rows, &session_key(session));
            let entry = state.finishing.get_mut(session).unwrap();
            entry.busy = false;
            let old = std::mem::replace(&mut entry.numbers, numbers);
            forget(&mut state, old);
            let name = state
                .sessions
                .iter()
                .find(|s| s.id == session)
                .map(display_name)
                .unwrap_or_default();
            (transport, link.chat, json!(keyboard), name)
        };
        let sent = self.about(transport.as_ref(), session, |thread| {
            // Its own thread names the session already.
            let text = match thread {
                Some(_) => text.to_owned(),
                None => format!("<b>{}</b>\n{text}", escape(&name)),
            };
            let body = message_body(chat, &text, keyboard.clone());
            patient(|| transport.call("sendMessage", &in_thread(body.clone(), thread), STEP))
        });
        let mut state = self.state.lock().unwrap();
        let Some(id) = sent.ok().and_then(|sent| int(&sent["message_id"])) else {
            // Not sent: the next look says it again.
            if state
                .finishing
                .get(session)
                .is_some_and(|e| e.serial == serial)
            {
                self.finish_retire(&mut state, session);
            }
            return;
        };
        remember(&mut state, id, session.to_owned());
        match state.finishing.get_mut(session) {
            Some(entry) if entry.serial == serial && !entry.busy => entry.message = Some(id),
            // Over while it was on its way.
            _ if !rows.is_empty() => self.finish_bare(&state, id),
            _ => {}
        }
    }

    /// Takes the buttons off a message.
    fn finish_bare(&self, state: &State, message: i64) {
        if let Some(chat) = state.link.as_ref().map(|l| l.chat) {
            self.enqueue(Job::Call {
                method: "editMessageReplyMarkup",
                body: json!({"chat_id": chat, "message_id": message, "reply_markup": {"inline_keyboard": []}}),
            });
        }
    }

    /// The buttons a session's step has out, gone from its message.
    fn finish_buttons_off(&self, state: &mut State, session: &str) {
        let Some(entry) = state.finishing.get_mut(session) else {
            return;
        };
        let numbers = std::mem::take(&mut entry.numbers);
        let message = entry.message.take();
        let any = !numbers.is_empty();
        forget(state, numbers);
        if let Some(message) = message.filter(|_| any) {
            self.finish_bare(state, message);
        }
    }

    pub(super) fn finish_retire(&self, state: &mut State, session: &str) {
        self.finish_buttons_off(state, session);
        state.finishing.remove(session);
    }

    /// At each look at the sessions: a step whose agent works again goes,
    /// and running checks are asked about once due.
    pub(super) fn finish_sync(&self, state: &mut State, now: f64) {
        let known: Vec<(String, bool, Option<f64>)> = state
            .finishing
            .iter()
            .map(|(id, e)| (id.clone(), e.busy, e.look_at))
            .collect();
        for (id, busy, look_at) in known {
            if busy {
                continue;
            }
            let rests = state
                .sessions
                .iter()
                .find(|s| s.id == id)
                .is_some_and(|s| !s.phase.is_active() && !s.phase.is_waiting());
            if !rests {
                self.finish_retire(state, &id);
            } else if let Some(at) = look_at {
                if at <= now {
                    state.finishing.get_mut(&id).unwrap().look_at = None;
                    self.finish_look(id, Why::Checks);
                } else {
                    resync_by(state, at);
                }
            }
        }
    }

    /// A step was taken somewhere: the buttons about the one before go.
    pub fn finish_changed(&self) {
        let known: Vec<String> = {
            let state = self.state.lock().unwrap();
            let idle = state.finishing.iter().filter(|(_, e)| !e.busy);
            idle.map(|(id, _)| id.clone()).collect()
        };
        for session in known {
            self.finish_look(session, Why::Elsewhere);
        }
    }

    /// A tap on a step's button. One tapped before has no number left, so it
    /// never gets here twice.
    pub(super) fn finish_tap(
        &self,
        state: &mut State,
        take: Take,
        session: &Session,
        to: To,
    ) -> Vec<Effect> {
        match take {
            Take::SeeChanges => return self.diff(state, session, to),
            Take::ShowLog => {}
            _ => {
                self.finish_buttons_off(state, &session.id);
                state.finish_serial += 1;
                let serial = state.finish_serial;
                let Some(entry) = state.finishing.get_mut(&session.id) else {
                    return Vec::new();
                };
                entry.busy = true;
                entry.serial = serial;
                entry.look_at = None;
            }
        }
        vec![Effect::Finish {
            session: session.id.clone(),
            name: display_name(session),
            take,
            to,
        }]
    }

    pub(super) fn finish_do(&self, session: String, name: String, take: Take, to: To) {
        let me = self.me.clone();
        self.in_turn(&session.clone(), to, move |_, transport| {
            me.upgrade()?
                .finish_work(&session, &name, take, to, transport?)
        });
    }

    /// What a button does; the words that tell how it went.
    fn finish_work(
        &self,
        session: &str,
        name: &str,
        take: Take,
        to: To,
        transport: &dyn Transport,
    ) -> Option<String> {
        let (work, serial, prompt, hide) = {
            let state = self.state.lock().unwrap();
            let entry = state.finishing.get(session)?;
            (
                entry.work.clone(),
                entry.serial,
                entry.prompt.clone(),
                state.settings.hide_code,
            )
        };
        let ask = |text: &str, no: Button, yes: Button| {
            self.finish_send(session, serial, text, &[vec![no, yes]]);
        };
        let cancel = || button("Cancel", Take::Cancel);
        // Told before the next step's message, which comes after it.
        let tell = |words: &str| {
            let _ = patient(|| transport.call("sendMessage", &to.body(words, json!([])), STEP));
        };
        match take {
            Take::SeeChanges => return None,
            Take::Commit(with_pr) => {
                let title = match (with_pr, work.pr.is_some()) {
                    (false, _) => "Commit",
                    (true, true) => "Commit and push",
                    (true, false) => "Commit and open PR",
                };
                ask(
                    &commit_question(&work, name, with_pr, hide),
                    cancel(),
                    button(title, Take::CommitNow(with_pr)),
                );
                return None;
            }
            Take::CommitNow(with_pr) => {
                let files = picked(&work);
                let branch = work.branch_idea.as_deref().filter(|_| work.needs_branch);
                let made = self.host.finish_commit(
                    session,
                    &work.head,
                    &files,
                    &first_message(name),
                    branch,
                );
                match made {
                    Err(problem) => tell(&said(&problem)),
                    Ok(head) => {
                        tell(&format!(
                            "Committed {}.",
                            count(files.len(), "file", "files")
                        ));
                        if with_pr {
                            self.finish_open(session, &head, None, &tell);
                        }
                    }
                }
            }
            Take::OpenPr => {
                let branch = work.branch_idea.as_deref().filter(|_| work.needs_branch);
                self.finish_open(session, &work.head, branch, &tell);
            }
            Take::ShowLog => {
                let check = work.pr.as_ref()?.broken()?.name.clone();
                if hide {
                    return Some(diff::HIDDEN.to_owned());
                }
                return Some(match self.host.finish_log(session, &check) {
                    // Don't send code may have come on while it was read.
                    Ok(_) if self.state.lock().unwrap().settings.hide_code => {
                        diff::HIDDEN.to_owned()
                    }
                    Ok(log) => format!("<pre>{}</pre>", escape(&end_of(&log, 3000))),
                    Err(problem) => said(&problem),
                });
            }
            Take::Fix => {
                let check = work.pr.as_ref()?.broken()?.clone();
                let log = check
                    .log
                    .then(|| self.host.finish_log(session, &check.name).ok())
                    .flatten();
                let prompt = fix_prompt(&work, log.as_deref());
                let hide = {
                    let mut state = self.state.lock().unwrap();
                    if let Some(entry) = state.finishing.get_mut(session) {
                        entry.prompt = prompt.clone();
                    }
                    state.settings.hide_code
                };
                let text = if hide {
                    format!(
                        "Send the agent the name of the failed check, {}, and the end of its log? The log stays on the computer.",
                        escape(&check.name)
                    )
                } else {
                    let shown = if prompt.chars().count() > 3000 {
                        let (first, rest) = prompt.split_once("\n\n").unwrap_or(("", &prompt));
                        format!("{first}\n\n… {}", end_of(rest, 2800))
                    } else {
                        prompt
                    };
                    format!("Send this to the agent?\n<pre>{}</pre>", escape(&shown))
                };
                ask(&text, cancel(), button("Send", Take::FixNow));
                return None;
            }
            Take::FixNow => match self.host.reply(session, &prompt, &[], hide) {
                None => {
                    // The agent works on it: its next end says where things are.
                    let mut state = self.state.lock().unwrap();
                    self.finish_retire(&mut state, session);
                    return Some(messages::sent_to(name));
                }
                Some(why) => tell(&messages::reply_failed(why, name)),
            },
            Take::CleanUp => {
                let now = self.host.finish_status(session, Look::Fresh);
                let merged = now.as_ref().is_some_and(|w| w.step == Step::Merged);
                if !merged && let Some(pr) = work.pr.as_ref() {
                    self.finish_send(
                        session,
                        serial,
                        &format!(
                            "{} isn’t merged yet. Merge it on GitHub, then clean up.",
                            link(pr)
                        ),
                        &[vec![button("Clean up", Take::CleanUp)]],
                    );
                    return None;
                }
            }
            Take::CleanUpNow(anyway) => {
                match self.host.finish_clean_up(session, &work.head, anyway) {
                    Ok(()) => {
                        let mut state = self.state.lock().unwrap();
                        self.finish_retire(&mut state, session);
                        return Some("All done. The worktree and its branch are gone.".to_owned());
                    }
                    Err(Problem::Unsaved) => {
                        ask(
                            "This worktree has unsaved changes. Remove it anyway?",
                            cancel(),
                            button("Remove anyway", Take::CleanUpNow(true)),
                        );
                        return None;
                    }
                    Err(problem) => tell(&said(&problem)),
                }
            }
            Take::Keep => match self.host.finish_keep(session, &work.head) {
                Ok(()) => {
                    let mut state = self.state.lock().unwrap();
                    self.finish_retire(&mut state, session);
                    return Some("Kept. Openbar won’t ask about this worktree again.".to_owned());
                }
                Err(problem) => tell(&said(&problem)),
            },
            Take::Cancel => {}
        }
        self.finish_read(session, Why::Acted);
        None
    }

    fn finish_open(&self, session: &str, head: &str, branch: Option<&str>, tell: &dyn Fn(&str)) {
        match self.host.finish_open_pr(session, head, branch) {
            // The next step's message says it is open.
            Ok(Opened::Pr { .. }) => {}
            Ok(Opened::Pushed { url: Some(url) }) => tell(&format!(
                "The branch is pushed. <a href=\"{}\">Open the PR here</a>.",
                escape(&url).replace('"', "&quot;")
            )),
            Ok(Opened::Pushed { url: None }) => tell("The branch is pushed."),
            Err(problem) => tell(&said(&problem)),
        }
    }
}
