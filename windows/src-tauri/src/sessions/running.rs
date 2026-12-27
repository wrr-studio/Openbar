// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! What a session left running (#440): the dev servers, watchers and other
//! commands an agent started that are still alive, with the ports they
//! listen on, read from the agent's own process tree.
//!
//! An agent runs each command through a shell of its own (`bash -c`,
//! `powershell -Command`, `cmd /c`), a direct child of the agent or of its
//! sandbox. Every such shell still alive is one item; the agent's other
//! children (MCP servers, language servers) are its helpers and are left out.
//! An item shows when it listens on a port, or once the turn that started it
//! is over: a command that is still running then was left running.

use std::collections::HashMap;
use std::sync::Mutex;

use serde::Serialize;

use super::models::{Provider, Session, Time};

/// One command a session left running.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RunningTask {
    /// The shell's pid and start, which Stop names it by.
    pub id: String,
    /// The program that runs, shortened: `npm run dev`, `vite --port 5173`.
    pub command: String,
    /// The TCP ports it or its children listen on, lowest first.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub ports: Vec<u16>,
    /// When its shell started.
    pub started: Time,
    /// Found by the session's folder and start, not under its agent: it left
    /// the agent's tree (`nohup`, `disown`), so it has no Stop.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub guess: bool,
}

/// A process as the table lists it.
#[derive(Clone, Debug, PartialEq)]
pub struct Proc {
    pub pid: u32,
    pub parent: u32,
    /// The program's file name, lowercase, with no `.exe`.
    pub name: String,
    /// Seconds since the Unix epoch.
    pub started: f64,
}

/// Shells an agent runs its commands in.
const SHELLS: [&str; 11] = [
    "bash",
    "sh",
    "zsh",
    "dash",
    "fish",
    "ksh",
    "mksh",
    "nu",
    "pwsh",
    "powershell",
    "cmd",
];

/// Sandboxes an agent puts its shells in: the shell is their child.
const WRAPPERS: [&str; 6] = [
    "bwrap",
    "firejail",
    "sandbox-exec",
    "codex-linux-sandbox",
    "codex-windows-sandbox",
    "codex-command-runner",
];

/// Interpreters whose script names the program better than they do.
const INTERPRETERS: [&str; 8] = [
    "node", "bun", "deno", "python", "python3", "ruby", "php", "java",
];

/// A program the agent started directly counts as a command only this
/// long after the agent itself: its helpers start with it.
const LATE: f64 = 10.0;
/// How soon after the shell it forked from an MSYS fork's child starts.
const FORK_GAP: f64 = 2.0;

/// The agent's own helpers, by what they run: MCP servers, language servers.
fn is_helper(args: &[String]) -> bool {
    // Claude Code keeps a Mac awake through `caffeinate` while it works.
    if args.first().is_some_and(|a| base_name(a) == "caffeinate") {
        return true;
    }
    const MARKS: [&str; 9] = [
        "mcp",
        "language-server",
        "languageserver",
        "lsp",
        "tsserver",
        "rust-analyzer",
        "gopls",
        "pyright",
        "app-server",
    ];
    args.iter().any(|arg| {
        let lower = arg.to_ascii_lowercase();
        MARKS.iter().any(|mark| lower.contains(mark))
    })
}

/// A command younger than this is not listed: hooks and status lines are
/// shells too, and end within a second.
const MIN_AGE: f64 = 3.0;

fn base_name(name: &str) -> String {
    let file = name.rsplit(['/', '\\']).next().unwrap_or(name);
    let lower = file.to_ascii_lowercase();
    lower.strip_suffix(".exe").unwrap_or(&lower).to_owned()
}

fn is_shell(name: &str) -> bool {
    SHELLS.contains(&name)
}

fn is_wrapper(name: &str) -> bool {
    WRAPPERS.contains(&name)
}

/// Windows gives a console program's shell a console host of its own
/// (`conhost.exe 0x4`), started before the program itself: never the
/// command, nor one of the agent's.
fn is_console_host(name: &str) -> bool {
    matches!(name, "conhost" | "openconsole")
}

/// Whether the shell runs a command it was given (`-c`, `-lc`, `/c`,
/// `-Command`), not a script or a prompt of its own.
fn runs_command(args: &[String]) -> bool {
    args.iter().skip(1).any(|arg| {
        let lower = arg.to_ascii_lowercase();
        if let Some(flags) = lower.strip_prefix('/') {
            return flags == "c" || flags == "k";
        }
        let Some(flags) = lower.strip_prefix('-') else {
            return false;
        };
        if matches!(flags, "command" | "encodedcommand" | "ec" | "e") {
            return true;
        }
        !flags.starts_with('-')
            && !flags.is_empty()
            && flags.chars().all(|c| c.is_ascii_alphabetic())
            && flags.contains('c')
    })
}

/// A process's arguments, blank ones too; none when they can't be read. A
/// program that renames itself, as Kimi Code does, writes over them and leaves
/// blanks: these go when it is at a terminal, where only a person reads it.
pub fn command_line(pid: u32) -> Vec<String> {
    let mut args = platform::command_line(pid);
    if args.iter().any(String::is_empty) && platform::at_terminal(pid) {
        args.retain(|arg| !arg.is_empty());
    }
    args
}

/// Splits a Windows command line into its words, keeping quoted ones whole.
pub fn split_command_line(line: &str) -> Vec<String> {
    let mut words = Vec::new();
    let mut word = String::new();
    let mut quoted = false;
    let mut any = false;
    for c in line.chars() {
        match c {
            '"' => {
                quoted = !quoted;
                any = true;
            }
            c if c.is_whitespace() && !quoted => {
                if any {
                    words.push(std::mem::take(&mut word));
                    any = false;
                }
            }
            c => {
                word.push(c);
                any = true;
            }
        }
    }
    if any {
        words.push(word);
    }
    words
}

/// What a program's words show: its name and arguments, with an
/// interpreter's script in its place (`node …/.bin/vite` is `vite`).
pub fn label(args: &[String]) -> Option<String> {
    let first = args.first()?;
    let mut name = base_name(first);
    let mut rest = &args[1..];
    if INTERPRETERS.iter().any(|i| {
        name == *i
            || name
                .strip_prefix(i)
                .is_some_and(|v| v.starts_with(['.', '-']))
    }) && let Some(script) = rest.first()
        && !script.starts_with('-')
        && (script.contains('/') || script.contains('\\'))
    {
        let file = base_name(script);
        let file = file
            .strip_suffix(".js")
            .or_else(|| file.strip_suffix(".mjs"))
            .or_else(|| file.strip_suffix(".cjs"))
            .or_else(|| file.strip_suffix(".py"))
            .unwrap_or(&file);
        name = file.strip_suffix("-cli").unwrap_or(file).to_owned();
        rest = &rest[1..];
    }
    let mut text = name;
    for arg in rest {
        text.push(' ');
        text.push_str(arg);
    }
    const LIMIT: usize = 120;
    if text.chars().count() > LIMIT {
        text = text.chars().take(LIMIT - 1).collect::<String>() + "…";
    }
    Some(text)
}

/// The command a shell was given, for a shell that runs only builtins.
fn shell_command(args: &[String]) -> Option<String> {
    let at = args
        .iter()
        .position(|arg| runs_command(&[String::new(), arg.clone()]))?;
    let text = args.get(at + 1..)?.join(" ");
    // Claude Code wraps its command in a snapshot of the shell: the part
    // after `eval` is what it ran.
    let text = match text.rfind("&& eval '") {
        Some(at) => {
            let inner = &text[at + "&& eval '".len()..];
            inner
                .split("' < /dev/null")
                .next()
                .unwrap_or(inner)
                .to_owned()
        }
        None => text,
    };
    label(&[text.trim().to_owned()])
}

/// The process table, by pid, with each process's children.
pub struct Table {
    procs: HashMap<u32, Proc>,
    children: HashMap<u32, Vec<u32>>,
}

impl Table {
    pub fn new(list: Vec<Proc>) -> Self {
        let mut children: HashMap<u32, Vec<u32>> = HashMap::new();
        for proc in &list {
            children.entry(proc.parent).or_default().push(proc.pid);
        }
        let procs = list.into_iter().map(|p| (p.pid, p)).collect();
        Table { procs, children }
    }

    pub fn get(&self, pid: u32) -> Option<&Proc> {
        self.procs.get(&pid)
    }

    /// The children of `pid`, oldest first; one that started before its
    /// parent is a stranger that reused a pid, and is left out.
    fn children_of(&self, pid: u32) -> Vec<&Proc> {
        let Some(parent) = self.procs.get(&pid) else {
            return Vec::new();
        };
        let mut found: Vec<&Proc> = self
            .children
            .get(&pid)
            .into_iter()
            .flatten()
            .filter(|child| **child != pid)
            .filter_map(|child| self.procs.get(child))
            .filter(|child| child.started + 0.5 >= parent.started)
            .collect();
        found.sort_by(|a, b| a.started.total_cmp(&b.started));
        found
    }

    /// `pid` and everything under it, parents before their children.
    pub fn tree(&self, pid: u32) -> Vec<u32> {
        let mut out = vec![pid];
        let mut at = 0;
        while at < out.len() && out.len() < 512 {
            let next: Vec<u32> = self.children_of(out[at]).iter().map(|c| c.pid).collect();
            out.extend(next);
            at += 1;
        }
        out
    }

    /// Git for Windows' bash (MSYS) runs a program by forking: it starts a
    /// new process for the child and ends the one in between, so `npm run
    /// dev` under Claude Code's shell lands under a parent that is gone,
    /// outside the agent's tree. Each such `orphan` (a shell whose parent
    /// is gone, its start known), oldest first, is given back to the shell
    /// it forked from: of the MSYS shells (`msys`) with a known start, in
    /// the same folder, started at most `FORK_GAP` before it and waiting on
    /// their forks (only console hosts and shells under them in the table
    /// as read), the last one to start, preferring one not given a fork
    /// this round (`a & b` gives one shell two). Returns the orphans adopted.
    pub fn adopt_forks(
        &mut self,
        orphans: &[u32],
        cwd: &impl Fn(u32) -> Option<String>,
        msys: &impl Fn(u32) -> bool,
    ) -> Vec<u32> {
        let mut order: Vec<(u32, f64)> = orphans
            .iter()
            .filter_map(|pid| self.procs.get(pid).map(|p| (*pid, p.started)))
            .filter(|(_, started)| *started > 0.0)
            .collect();
        order.sort_by(|a, b| a.1.total_cmp(&b.1));
        // Waiting is judged on the parents as read, before any adoption.
        let waiting: Vec<u32> = self
            .procs
            .values()
            .filter(|p| is_shell(&p.name) && p.started > 0.0)
            .filter(|p| {
                self.children_of(p.pid)
                    .iter()
                    .all(|child| is_console_host(&child.name) || is_shell(&child.name))
            })
            .map(|p| p.pid)
            .collect();
        let mut adopted = Vec::new();
        let mut fathers: Vec<u32> = Vec::new();
        for (orphan, started) in order {
            if !self.procs.get(&orphan).is_some_and(|p| is_shell(&p.name)) {
                continue;
            }
            let Some(folder) = cwd(orphan) else {
                continue;
            };
            let candidates: Vec<(u32, f64)> = waiting
                .iter()
                .filter(|pid| **pid != orphan && !orphans.contains(pid))
                .filter_map(|pid| self.procs.get(pid))
                .filter(|p| p.started <= started && started - p.started <= FORK_GAP)
                .filter(|p| msys(p.pid))
                .filter(|p| cwd(p.pid).is_some_and(|f| same_folder(&f, &folder)))
                .map(|p| (p.pid, p.started))
                .collect();
            let last = |fresh: bool| {
                candidates
                    .iter()
                    .filter(|(pid, _)| !fresh || !fathers.contains(pid))
                    .max_by(|a, b| a.1.total_cmp(&b.1))
                    .map(|(pid, _)| *pid)
            };
            let Some(parent) = last(true).or_else(|| last(false)) else {
                continue;
            };
            if let Some(proc) = self.procs.get_mut(&orphan) {
                if let Some(old) = self.children.get_mut(&proc.parent) {
                    old.retain(|pid| *pid != orphan);
                }
                proc.parent = parent;
            }
            self.children.entry(parent).or_default().push(orphan);
            fathers.push(parent);
            adopted.push(orphan);
        }
        adopted
    }

    /// The commands `owner` runs, through its sandboxes: each shell it ran a
    /// command in, and a program a shell handed itself over to (`bash -lc
    /// "npm run dev"` becomes `npm`) once it started well after the agent,
    /// unlike its helpers, which start with it.
    pub fn command_roots(&self, owner: u32, args: &impl Fn(u32) -> Vec<String>) -> Vec<u32> {
        let Some(agent) = self.procs.get(&owner) else {
            return Vec::new();
        };
        let mut roots = Vec::new();
        let mut look = vec![(owner, 0)];
        while let Some((pid, depth)) = look.pop() {
            for child in self.children_of(pid) {
                if is_shell(&child.name) {
                    if runs_command(&args(child.pid)) {
                        roots.push(child.pid);
                    }
                } else if is_wrapper(&child.name) {
                    if depth < 3 {
                        look.push((child.pid, depth + 1));
                    }
                } else if is_console_host(&child.name) {
                    continue;
                } else if child.started - agent.started >= LATE && !is_helper(&args(child.pid)) {
                    roots.push(child.pid);
                }
            }
        }
        roots
    }
}

/// A command shell found for a session, with what it holds.
#[derive(Clone, Debug, PartialEq)]
pub struct Found {
    pub shell: u32,
    pub started: f64,
    pub members: Vec<u32>,
    pub task: RunningTask,
}

/// What each owner process left running, as `Found` items.
pub fn find(
    table: &Table,
    owner: u32,
    now: Time,
    args: &impl Fn(u32) -> Vec<String>,
    ours: &impl Fn(u32) -> bool,
    ports: &impl Fn(&[u32]) -> Vec<u16>,
) -> Vec<Found> {
    let mut out = Vec::new();
    for shell in table.command_roots(owner, args) {
        let Some(root) = table.get(shell) else {
            continue;
        };
        if now - root.started < MIN_AGE {
            continue;
        }
        let members = table.tree(shell);
        // The island's own hook waits in a shell while it asks: not a task.
        if members.iter().any(|pid| ours(*pid)) {
            continue;
        }
        let program = members
            .iter()
            .filter_map(|pid| table.get(*pid))
            .find(|p| !is_shell(&p.name) && !is_wrapper(&p.name) && !is_console_host(&p.name))
            .and_then(|p| label(&args(p.pid)));
        let Some(command) = program.or_else(|| shell_command(&args(shell))) else {
            continue;
        };
        let mut found_ports = ports(&members);
        found_ports.sort_unstable();
        found_ports.dedup();
        out.push(Found {
            shell,
            started: root.started,
            members,
            task: RunningTask {
                id: format!("{shell}:{}", root.started.round() as i64),
                command,
                ports: found_ports,
                started: root.started,
                guess: false,
            },
        });
    }
    out.sort_by(|a, b| a.started.total_cmp(&b.started));
    out
}

/// Which processes run a session's commands: its own agent, or for a Codex
/// thread its app-server, which runs every thread's (`codex_servers`).
fn owners_of(session: &Session, codex_servers: &[u32]) -> Vec<u32> {
    if session.remote.is_some() || session.origin.is_some() {
        return Vec::new();
    }
    if session.pid > 0 {
        return vec![session.pid as u32];
    }
    if session.provider == Provider::Codex {
        return codex_servers.to_vec();
    }
    Vec::new()
}

// MARK: The tracker

#[derive(Clone)]
struct Item {
    session: String,
    shell: u32,
    started: f64,
    task: RunningTask,
}

struct Tracker {
    last: Time,
    items: Vec<Item>,
    /// The last snapshot of each session that had something running, so it
    /// can stay listed, ended, while that still runs after its agent exits.
    seen: Vec<Session>,
}

static TRACKER: Mutex<Tracker> = Mutex::new(Tracker {
    last: 0.0,
    items: Vec::new(),
    seen: Vec::new(),
});
static FOCUSED: Mutex<Option<String>> = Mutex::new(None);

/// The session whose page is open, which is read more often.
pub fn focus(session: Option<&str>) {
    *FOCUSED.lock().unwrap() = session.map(str::to_owned);
}

/// How often the processes are read: every two seconds while a session's
/// page is open, else every six.
fn interval() -> f64 {
    if FOCUSED.lock().unwrap().is_some() {
        2.0
    } else {
        6.0
    }
}

/// Sets each session's `running`, reading the processes when it is time,
/// and keeps a session whose agent exited listed, ended, while something it
/// left still runs.
pub fn decorate(sessions: &mut Vec<Session>, now: Time) {
    let mut tracker = TRACKER.lock().unwrap();
    let live: Vec<(String, i32)> = sessions.iter().map(|s| (s.id.clone(), s.pid)).collect();
    let mut left = false;
    for gone in tracker
        .seen
        .iter()
        .filter(|s| !live.iter().any(|(id, _)| *id == s.id))
    {
        // Its agent still runs under another id (`/clear`): the new
        // session's scan takes its commands.
        if gone.pid > 0 && live.iter().any(|(_, pid)| *pid == gone.pid) {
            left = true;
            continue;
        }
        left |= gone.ended.is_none();
        sessions.push(ended(gone, now));
    }
    // A session that just left is read at once, so what it left is
    // checked (and its new id's taken) without waiting for the next round.
    if left || now - tracker.last >= interval() || now < tracker.last {
        tracker.last = now;
        let previous = std::mem::take(&mut tracker.items);
        tracker.items = scan(sessions, &previous, now);
    }
    let Tracker { items, seen, .. } = &mut *tracker;
    sessions.retain(|s| s.ended.is_none() || items.iter().any(|item| item.session == s.id));
    for session in sessions.iter_mut() {
        let working = session.phase.is_working();
        session.running = items
            .iter()
            .filter(|item| item.session == session.id)
            .filter(|item| !working || !item.task.ports.is_empty())
            .map(|item| item.task.clone())
            .collect();
    }
    *seen = sessions
        .iter()
        .filter(|s| {
            items
                .iter()
                .any(|item| item.session == s.id && !item.task.guess)
        })
        .cloned()
        .collect();
}

/// A session whose agent exited, as it stays listed: at rest, with nothing
/// to answer, stop or reply to.
fn ended(last: &Session, now: Time) -> Session {
    let mut session = last.clone();
    session.ended = Some(last.ended.unwrap_or(now));
    session.pid = 0;
    session.phase = super::models::SessionPhase::Idle;
    session.phase_since = last.ended.unwrap_or(now);
    session.accepts_replies = false;
    session.can_stop = false;
    session.can_compact = false;
    session.permission = None;
    session.later_asks.clear();
    session.waiting_for = None;
    session.current_tool = None;
    session.background_label = None;
    session.wait_seen = None;
    session.waiting_diffs.clear();
    session.limit_stop = None;
    session.auto_continue = None;
    session
}

/// What a session's commands run and listen on, for telling which session a
/// captured window is of (#659). A guess is not tied to the session.
#[derive(Clone, Debug, Default)]
pub struct Reach {
    pub ports: Vec<u16>,
    pub processes: Vec<u32>,
}

/// The reach of every session with something running.
pub fn reaches() -> HashMap<String, Reach> {
    let items: Vec<Item> = {
        let tracker = TRACKER.lock().unwrap();
        tracker
            .items
            .iter()
            .filter(|item| !item.task.guess)
            .cloned()
            .collect()
    };
    let mut out: HashMap<String, Reach> = HashMap::new();
    if items.is_empty() {
        return out;
    }
    let shells: Vec<u32> = items.iter().map(|item| item.shell).collect();
    let table = platform::table(&shells);
    for item in items {
        let reach = out.entry(item.session).or_default();
        reach.ports.extend(&item.task.ports);
        // The pid must still be the shell the session started.
        if let Some(table) = &table
            && table
                .get(item.shell)
                .is_some_and(|p| (p.started - item.started).abs() < 1.0)
        {
            reach.processes.extend(table.tree(item.shell));
        }
    }
    out
}

/// An app's processes and the ports on this computer they are connected to:
/// which server a browser shows when it doesn't tell its address, and which
/// sessions run in a terminal or an editor.
pub fn reach_of(pid: u32) -> Reach {
    if pid <= 1 {
        return Reach::default();
    }
    let processes = platform::table(&[pid]).map_or(vec![pid], |table| table.tree(pid));
    let mut ports = platform::connected(&processes);
    ports.sort_unstable();
    ports.dedup();
    Reach { ports, processes }
}

/// Reads the next snapshot at once, as after a Stop.
pub fn refresh_soon() {
    TRACKER.lock().unwrap().last = 0.0;
}

fn scan(sessions: &[Session], previous: &[Item], now: Time) -> Vec<Item> {
    let wanted: Vec<&Session> = sessions
        .iter()
        .filter(|s| s.ended.is_none())
        .filter(|s| s.remote.is_none() && (s.pid > 0 || s.provider == Provider::Codex))
        .collect();
    // What was kept for a session no longer listed at all is let go.
    let previous: Vec<&Item> = previous
        .iter()
        .filter(|item| sessions.iter().any(|s| s.id == item.session))
        .collect();
    if wanted.is_empty() && previous.is_empty() {
        return Vec::new();
    }
    let agents: Vec<u32> = wanted
        .iter()
        .filter(|s| s.pid > 0)
        .map(|s| s.pid as u32)
        .collect();
    let mut roots = agents.clone();
    roots.extend(previous.iter().map(|item| item.shell));
    let Some(table) = platform::table(&roots) else {
        return Vec::new();
    };
    let codex_servers: Vec<u32> = if wanted.iter().any(|s| s.pid <= 0) {
        platform::codex_servers(&table)
    } else {
        Vec::new()
    };
    let ours = platform::ours();
    let is_ours = |pid: u32| ours.contains(&pid) || platform::is_island(pid);
    let strays = strays(&table, &wanted, &agents, now, &is_ours);
    // Only the processes under the agents can hold a session's ports, so
    // only theirs are looked at (on Linux, each one's open files), with the
    // commands kept from before and the servers that left an agent's tree.
    let reach: Vec<u32> = roots
        .iter()
        .chain(codex_servers.iter())
        .flat_map(|pid| table.tree(*pid))
        .chain(
            strays
                .iter()
                .flat_map(|stray| stray.members.iter().copied()),
        )
        .collect();
    let listening = platform::listening(&reach);
    let ports = |members: &[u32]| -> Vec<u16> {
        let mut found: Vec<u16> = members
            .iter()
            .flat_map(|pid| listening.get(pid).cloned().unwrap_or_default())
            .collect();
        found.sort_unstable();
        found.dedup();
        found
    };
    // A Codex app-server runs every thread: its shells go to the thread of
    // their folder, and to none when two threads share it.
    let mut by_owner: HashMap<u32, Vec<Found>> = HashMap::new();
    let mut items = Vec::new();
    for session in &wanted {
        let owners = owners_of(session, &codex_servers);
        for owner in owners {
            let found = by_owner
                .entry(owner)
                .or_insert_with(|| find(&table, owner, now, &platform::args, &is_ours, &ports));
            let shared = session.pid <= 0;
            for item in found.iter() {
                if shared {
                    let threads: Vec<Thread> = wanted
                        .iter()
                        .filter(|s| s.pid <= 0)
                        .map(|s| Thread {
                            id: s.id.as_str(),
                            cwd: s.cwd.as_str(),
                            calls: s.timeline.iter().map(|tool| tool.started).collect(),
                        })
                        .collect();
                    let folder = platform::cwd(item.shell);
                    if folder
                        .as_deref()
                        .and_then(|f| thread_of(f, item.started, &threads))
                        != Some(session.id.as_str())
                    {
                        continue;
                    }
                }
                items.push(Item {
                    session: session.id.clone(),
                    shell: item.shell,
                    started: item.started,
                    task: item.task.clone(),
                });
            }
        }
    }
    // A command seen under its agent stays its session's while it runs, also
    // once it left the tree: the agent exited, or the shell between them did.
    // A guess stays only beside one of those, with a session whose agent
    // exited: it alone never keeps a session listed, as it may be the
    // person's own. A session whose agent is still here has its guesses
    // looked for afresh below; one still listed after its agent is gone
    // keeps them.
    let searched = |id: &str| {
        wanted
            .iter()
            .any(|s| s.id == id && s.pid > 0 && table.get(s.pid as u32).is_some())
    };
    let tracked = previous.iter().filter(|item| !item.task.guess);
    let guessed = previous
        .iter()
        .filter(|item| item.task.guess && !searched(&item.session));
    for item in tracked.chain(guessed) {
        if items.iter().any(|i: &Item| i.shell == item.shell) {
            continue;
        }
        if item.task.guess
            && !items
                .iter()
                .any(|i: &Item| i.session == item.session && !i.task.guess)
        {
            continue;
        }
        let Some(proc) = table.get(item.shell) else {
            continue;
        };
        if (proc.started - item.started).abs() >= 1.0 {
            continue;
        }
        let mut task = item.task.clone();
        task.ports = ports(&table.tree(item.shell));
        items.push(Item {
            task,
            ..Item::clone(item)
        });
    }
    // A server started with `nohup` or `disown` left the agent's tree before
    // it was seen: one of the session's folder, started after its agent and
    // listening on a port is shown as a guess (#440).
    let taken: Vec<u32> = items
        .iter()
        .flat_map(|item| table.tree(item.shell))
        .collect();
    for stray in strays {
        if taken.contains(&stray.root) {
            continue;
        }
        let found_ports = ports(&stray.members);
        if found_ports.is_empty() {
            continue;
        }
        let Some(command) = stray
            .members
            .iter()
            .filter_map(|pid| table.get(*pid))
            .find(|p| !is_shell(&p.name) && !is_wrapper(&p.name) && !is_console_host(&p.name))
            .and_then(|p| label(&platform::args(p.pid)))
            .or_else(|| shell_command(&platform::args(stray.root)))
        else {
            continue;
        };
        items.push(Item {
            session: stray.session,
            shell: stray.root,
            started: stray.started,
            task: RunningTask {
                id: format!("{}:{}", stray.root, stray.started.round() as i64),
                command,
                ports: found_ports,
                started: stray.started,
                guess: true,
            },
        });
    }
    items.sort_by(|a, b| a.started.total_cmp(&b.started));
    items
}

/// Servers of terminal multiplexers, which detach from whoever started them.
const MULTIPLEXERS: &[&str] = &["tmux", "screen", "zellij", "abduco", "dtach"];

/// A process tree that left its agent's (`nohup`, `disown`) and may be one
/// of its session's commands.
struct Stray {
    session: String,
    root: u32,
    started: f64,
    members: Vec<u32>,
}

/// The processes that lost their parent since an agent started, each in its
/// session's folder, started after its agent: the servers it may have sent
/// off with `nohup` or `disown`. An agent can be an orphan itself (started
/// with `nohup`, its terminal closed): its own tree is never one.
fn strays(
    table: &Table,
    wanted: &[&Session],
    agents: &[u32],
    now: Time,
    is_ours: &impl Fn(u32) -> bool,
) -> Vec<Stray> {
    // The home folder is where the desktop starts its apps (Spotify,
    // Discord, an editor), each one a process that lost its parent: too
    // broad to guess by.
    let home = crate::hooks::installer::home_dir().map(|h| h.to_string_lossy().into_owned());
    let starts: Vec<(&Session, f64)> = wanted
        .iter()
        .filter(|s| s.pid > 0 && !s.cwd.is_empty())
        .filter(|s| !home.as_deref().is_some_and(|h| same_folder(h, &s.cwd)))
        .filter_map(|s| table.get(s.pid as u32).map(|agent| (*s, agent.started)))
        .collect();
    let Some(since) = starts.iter().map(|(_, at)| *at).reduce(f64::min) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for (root, started) in platform::orphans(table, since) {
        if now - started < MIN_AGE || agents.contains(&root) {
            continue;
        }
        // A terminal multiplexer's server detaches by itself, and holds the
        // person's own shells.
        if table
            .get(root)
            .is_some_and(|p| MULTIPLEXERS.contains(&p.name.as_str()))
        {
            continue;
        }
        let Some(folder) = platform::cwd(root) else {
            continue;
        };
        let Some((session, _)) = starts
            .iter()
            .filter(|(s, at)| started >= at + 1.0 && same_folder(&folder, &s.cwd))
            // Of two sessions in the folder, the one that started last.
            .max_by(|a, b| a.1.total_cmp(&b.1))
        else {
            continue;
        };
        let members = table.tree(root);
        if members
            .iter()
            .any(|pid| is_ours(*pid) || agents.contains(pid))
        {
            continue;
        }
        out.push(Stray {
            session: session.id.clone(),
            root,
            started,
            members,
        });
    }
    out
}

fn trim_folder(path: &str) -> String {
    let trimmed = path.trim_end_matches(['/', '\\']);
    let trimmed = if trimmed.is_empty() {
        &path[..path.len().min(1)]
    } else {
        trimmed
    };
    if cfg!(windows) {
        trimmed.to_lowercase()
    } else {
        trimmed.to_owned()
    }
}

/// Whether two paths name the same folder.
fn same_folder(a: &str, b: &str) -> bool {
    trim_folder(a) == trim_folder(b)
}

/// Whether a command's folder is a thread's folder or one inside it
/// (`cd web && npm run dev`).
fn within(folder: &str, cwd: &str) -> bool {
    let (folder, cwd) = (trim_folder(folder), trim_folder(cwd));
    if cwd.is_empty() {
        return false;
    }
    folder == cwd
        || ["/", "\\"].iter().any(|sep| {
            let prefix = if cwd.ends_with(*sep) {
                cwd.clone()
            } else {
                format!("{cwd}{sep}")
            };
            folder.starts_with(&prefix)
        })
}

/// A Codex thread as its app-server's commands are shared out: its folder,
/// and when each of its tool calls started.
struct Thread<'a> {
    id: &'a str,
    cwd: &'a str,
    calls: Vec<Time>,
}

/// How far a command's shell may start from the tool call that ran it: just
/// after it, give or take the clocks.
const CALL_BEFORE: f64 = 2.0;
const CALL_AFTER: f64 = 5.0;

/// Of the threads that share Codex's app-server, the one a command in
/// `folder`, whose shell started at `started`, belongs to: the one with the
/// deepest folder holding it. When several share that folder (an older
/// thread still loaded there), the one alone with a tool call that started
/// just before the shell; else none.
fn thread_of<'a>(folder: &str, started: f64, threads: &[Thread<'a>]) -> Option<&'a str> {
    let holding: Vec<&Thread> = threads
        .iter()
        .filter(|thread| within(folder, thread.cwd))
        .collect();
    let deepest = holding
        .iter()
        .map(|thread| trim_folder(thread.cwd).len())
        .max()?;
    let best: Vec<&&Thread> = holding
        .iter()
        .filter(|thread| trim_folder(thread.cwd).len() == deepest)
        .collect();
    if let [only] = best.as_slice() {
        return Some(only.id);
    }
    let mut called = best.iter().filter(|thread| {
        thread
            .calls
            .iter()
            .any(|call| started >= call - CALL_BEFORE && started <= call + CALL_AFTER)
    });
    let first = called.next()?;
    called.next().is_none().then_some(first.id)
}

/// Ends a command a session left running, with everything under its shell.
/// None when done, else why not.
pub fn stop(session: &str, task: &str) -> Option<&'static str> {
    let (shell, started) = {
        let tracker = TRACKER.lock().unwrap();
        let item = tracker
            .items
            .iter()
            .find(|item| item.session == session && item.task.id == task);
        match item {
            // A guess is not tied to the session: it may be the person's own.
            Some(item) if item.task.guess => return Some("unreachable"),
            Some(item) => (item.shell, item.started),
            None => return Some("missing"),
        }
    };
    let Some(table) = platform::table(&[shell]) else {
        return Some("unreachable");
    };
    // The pid must still be the shell the session started, not a stranger.
    match table.get(shell) {
        Some(proc) if (proc.started - started).abs() < 1.0 => {}
        _ => {
            refresh_soon();
            return Some("missing");
        }
    }
    let members = table.tree(shell);
    let marks: Vec<(u32, f64)> = members
        .iter()
        .filter_map(|pid| table.get(*pid).map(|p| (p.pid, p.started)))
        .collect();
    platform::terminate(&marks, false);
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_secs(3));
        let roots: Vec<u32> = marks.iter().map(|(pid, _)| *pid).collect();
        let Some(table) = platform::table(&roots) else {
            return;
        };
        let left: Vec<(u32, f64)> = marks
            .into_iter()
            .filter(|(pid, started)| {
                table
                    .get(*pid)
                    .is_some_and(|p| (p.started - started).abs() < 1.0)
            })
            .collect();
        if !left.is_empty() {
            platform::terminate(&left, true);
        }
        refresh_soon();
    });
    refresh_soon();
    None
}

// MARK: Linux

#[cfg(target_os = "linux")]
mod platform {
    use std::collections::{HashMap, HashSet};
    use std::path::Path;

    use super::{Proc, Table, base_name};

    fn boot_and_ticks() -> Option<(f64, f64)> {
        let per_second = unsafe { libc::sysconf(libc::_SC_CLK_TCK) };
        if per_second <= 0 {
            return None;
        }
        let boot: f64 = std::fs::read_to_string("/proc/stat")
            .ok()?
            .lines()
            .find_map(|line| line.strip_prefix("btime ")?.trim().parse().ok())?;
        Some((boot, per_second as f64))
    }

    /// Name, parent and start ticks from a `stat` line.
    pub(super) fn parse_stat(text: &str) -> Option<(String, u32, u64)> {
        let open = text.find('(')?;
        let close = text.rfind(')')?;
        let name = text.get(open + 1..close)?.to_owned();
        let mut fields = text[close + 1..].split_whitespace();
        let _state = fields.next()?;
        let parent = fields.next()?.parse().ok()?;
        let started = fields.nth(17)?.parse().ok()?;
        Some((name, parent, started))
    }

    pub fn table(_roots: &[u32]) -> Option<Table> {
        let (boot, per_second) = boot_and_ticks()?;
        let mut list = Vec::new();
        for entry in std::fs::read_dir("/proc").ok()?.flatten() {
            let Some(pid) = entry
                .file_name()
                .to_str()
                .and_then(|n| n.parse::<u32>().ok())
            else {
                continue;
            };
            let Ok(text) = std::fs::read_to_string(entry.path().join("stat")) else {
                continue;
            };
            if let Some((name, parent, ticks)) = parse_stat(&text) {
                list.push(Proc {
                    pid,
                    parent,
                    name: base_name(&name),
                    started: boot + ticks as f64 / per_second,
                });
            }
        }
        Some(Table::new(list))
    }

    /// Its arguments with the blank ones kept: a program that renames itself
    /// writes over them, and leaves blanks where they were.
    pub fn command_line(pid: u32) -> Vec<String> {
        let raw = std::fs::read(format!("/proc/{pid}/cmdline")).unwrap_or_default();
        let raw = raw.strip_suffix(&[0]).unwrap_or(&raw);
        if raw.is_empty() {
            return Vec::new();
        }
        raw.split(|&b| b == 0)
            .map(|a| String::from_utf8_lossy(a).into_owned())
            .collect()
    }

    pub fn at_terminal(pid: u32) -> bool {
        crate::linux::process::at_terminal(pid)
    }

    pub fn args(pid: u32) -> Vec<String> {
        let Ok(raw) = std::fs::read(format!("/proc/{pid}/cmdline")) else {
            return Vec::new();
        };
        raw.split(|&b| b == 0)
            .filter(|a| !a.is_empty())
            .map(|a| String::from_utf8_lossy(a).into_owned())
            .collect()
    }

    pub fn cwd(pid: u32) -> Option<String> {
        std::fs::read_link(format!("/proc/{pid}/cwd"))
            .ok()
            .map(|p| p.to_string_lossy().into_owned())
    }

    pub fn ours() -> HashSet<u32> {
        HashSet::from([std::process::id()])
    }

    /// A copy of the island, such as the hook it runs as.
    pub fn is_island(pid: u32) -> bool {
        let mine = std::env::current_exe().ok();
        let theirs = std::fs::read_link(format!("/proc/{pid}/exe")).ok();
        mine.is_some() && mine == theirs
    }

    pub fn codex_servers(table: &Table) -> Vec<u32> {
        table
            .procs
            .values()
            .filter(|p| p.name == "codex")
            .filter(|p| args(p.pid).iter().any(|a| a == "app-server"))
            .map(|p| p.pid)
            .collect()
    }

    /// Processes that lost their parent and were taken in by init or the
    /// user's service manager, started since `since`.
    pub fn orphans(table: &Table, since: f64) -> Vec<(u32, f64)> {
        table
            .procs
            .values()
            .filter(|p| p.started >= since)
            .filter(|p| {
                p.parent == 1
                    || table
                        .get(p.parent)
                        .is_some_and(|parent| parent.name == "systemd")
            })
            .map(|p| (p.pid, p.started))
            .collect()
    }

    /// The listening TCP sockets' ports, by inode, from `/proc/net/tcp` and `tcp6`.
    pub(super) fn listen_inodes(text: &str, out: &mut HashMap<u64, u16>) {
        for line in text.lines().skip(1) {
            let fields: Vec<&str> = line.split_whitespace().collect();
            if fields.len() < 10 || fields[3] != "0A" {
                continue;
            }
            let Some(port) = fields[1]
                .rsplit(':')
                .next()
                .and_then(|p| u16::from_str_radix(p, 16).ok())
            else {
                continue;
            };
            if let Ok(inode) = fields[9].parse::<u64>()
                && inode != 0
            {
                out.insert(inode, port);
            }
        }
    }

    /// The ports each of `pids` listens on, for the processes we may read.
    pub fn listening(pids: &[u32]) -> HashMap<u32, Vec<u16>> {
        let mut inodes = HashMap::new();
        for file in ["/proc/net/tcp", "/proc/net/tcp6"] {
            if let Ok(text) = std::fs::read_to_string(file) {
                listen_inodes(&text, &mut inodes);
            }
        }
        by_inode(pids, &inodes)
    }

    /// The ports of the sockets each of `pids` holds.
    fn by_inode(pids: &[u32], inodes: &HashMap<u64, u16>) -> HashMap<u32, Vec<u16>> {
        let mut out: HashMap<u32, Vec<u16>> = HashMap::new();
        if inodes.is_empty() {
            return out;
        }
        for &pid in pids {
            let Ok(fds) = std::fs::read_dir(Path::new("/proc").join(pid.to_string()).join("fd"))
            else {
                continue;
            };
            for fd in fds.flatten() {
                let Ok(target) = std::fs::read_link(fd.path()) else {
                    continue;
                };
                let target = target.to_string_lossy();
                let Some(inode) = target
                    .strip_prefix("socket:[")
                    .and_then(|r| r.strip_suffix(']'))
                    .and_then(|n| n.parse::<u64>().ok())
                else {
                    continue;
                };
                if let Some(port) = inodes.get(&inode) {
                    out.entry(pid).or_default().push(*port);
                }
            }
        }
        out
    }

    /// The ports on this computer the `pids` are connected to, by inode.
    pub(super) fn local_peers(text: &str, out: &mut HashMap<u64, u16>) {
        for line in text.lines().skip(1) {
            let fields: Vec<&str> = line.split_whitespace().collect();
            if fields.len() < 10 || fields[3] != "01" {
                continue;
            }
            let Some((address, port)) = fields[2].rsplit_once(':') else {
                continue;
            };
            // 127.0.0.0/8 and ::1, as the kernel writes them (words in host order).
            let loopback = (address.len() == 8 && address.ends_with("7F"))
                || address == "00000000000000000000000001000000"
                || (address.starts_with("0000000000000000FFFF0000") && address.ends_with("7F"));
            if let (true, Ok(port), Ok(inode)) = (
                loopback,
                u16::from_str_radix(port, 16),
                fields[9].parse::<u64>(),
            ) && inode != 0
            {
                out.insert(inode, port);
            }
        }
    }

    pub fn connected(pids: &[u32]) -> Vec<u16> {
        let mut inodes = HashMap::new();
        for file in ["/proc/net/tcp", "/proc/net/tcp6"] {
            if let Ok(text) = std::fs::read_to_string(file) {
                local_peers(&text, &mut inodes);
            }
        }
        by_inode(pids, &inodes).into_values().flatten().collect()
    }

    /// Asks each process to end (SIGTERM), or ends it (SIGKILL), children first.
    pub fn terminate(marks: &[(u32, f64)], force: bool) {
        let signal = if force { libc::SIGKILL } else { libc::SIGTERM };
        for (pid, _) in marks.iter().rev() {
            unsafe {
                libc::kill(*pid as libc::pid_t, signal);
            }
        }
    }
}

// MARK: Windows

#[cfg(windows)]
mod platform {
    use std::collections::{HashMap, HashSet};

    use super::{Proc, Table, base_name, split_command_line};
    use crate::hosts::process;

    pub fn table(roots: &[u32]) -> Option<Table> {
        use windows::Win32::Foundation::CloseHandle;
        use windows::Win32::System::Diagnostics::ToolHelp::{
            CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW,
            TH32CS_SNAPPROCESS,
        };
        let mut rows: Vec<(u32, u32, String)> = Vec::new();
        unsafe {
            let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0).ok()?;
            let mut entry = PROCESSENTRY32W {
                dwSize: size_of::<PROCESSENTRY32W>() as u32,
                ..Default::default()
            };
            if Process32FirstW(snapshot, &mut entry).is_ok() {
                loop {
                    let len = entry
                        .szExeFile
                        .iter()
                        .position(|&c| c == 0)
                        .unwrap_or(entry.szExeFile.len());
                    rows.push((
                        entry.th32ProcessID,
                        entry.th32ParentProcessID,
                        String::from_utf16_lossy(&entry.szExeFile[..len]),
                    ));
                    if Process32NextW(snapshot, &mut entry).is_err() {
                        break;
                    }
                }
            }
            let _ = CloseHandle(snapshot);
        }
        // A start time costs a handle: only for the processes under `roots`
        // (the agents, and a Codex app-server found by name), which are
        // all a session can reach; the rest start at 0.
        let list = rows
            .into_iter()
            .map(|(pid, parent, name)| Proc {
                pid,
                parent,
                name: base_name(&name),
                started: 0.0,
            })
            .collect::<Vec<_>>();
        let mut table = Table::new(list);
        let mut reach: Vec<u32> = roots.to_vec();
        reach.extend(
            table
                .procs
                .values()
                .filter(|p| p.name == "codex")
                .map(|p| p.pid),
        );
        let mut at = 0;
        while at < reach.len() && reach.len() < 4096 {
            let pid = reach[at];
            if let Some(kids) = table.children.get(&pid) {
                reach.extend(kids.iter().copied().filter(|k| *k != pid));
            }
            at += 1;
        }
        for pid in &reach {
            if let Some(started) = process::started_at(*pid)
                && let Some(proc) = table.procs.get_mut(pid)
            {
                proc.started = started;
            }
        }
        // Git Bash's forks: a shell of its own runtime (`usr\bin`) whose
        // parent is gone (or whose parent's pid now names a younger
        // process) goes back under the shell it forked from, so the program
        // it runs stays in its command's tree.
        let msys = |pid: u32| {
            process::image_path(pid).is_some_and(|path| {
                path.to_string_lossy()
                    .to_ascii_lowercase()
                    .contains("\\usr\\bin\\")
            })
        };
        let shells: Vec<(u32, u32)> = table
            .procs
            .values()
            .filter(|p| super::is_shell(&p.name) && p.parent != 0)
            .map(|p| (p.pid, p.parent))
            .collect();
        let mut forks = Vec::new();
        for (pid, parent) in shells {
            if !msys(pid) {
                continue;
            }
            let Some(started) = process::started_at(pid) else {
                continue;
            };
            let gone = !table.procs.contains_key(&parent)
                || process::started_at(parent).is_none_or(|at| at > started + 0.5);
            if let Some(proc) = table.procs.get_mut(&pid) {
                proc.started = started;
            }
            if gone {
                forks.push(pid);
            }
        }
        table.adopt_forks(&forks, &cwd, &msys);
        // What each fork runs gets its start, as the rest of the tree: an
        // adopted one's server is its command's, and one left out (`nohup`,
        // a shell that already ended) can still be shown as a guess.
        for orphan in forks {
            let mut under = vec![orphan];
            let mut at = 0;
            while at < under.len() && under.len() < 512 {
                let kids: Vec<u32> = table
                    .children
                    .get(&under[at])
                    .into_iter()
                    .flatten()
                    .copied()
                    .filter(|k| !under.contains(k))
                    .collect();
                under.extend(kids);
                at += 1;
            }
            for pid in under.into_iter().skip(1) {
                if let Some(started) = process::started_at(pid)
                    && let Some(proc) = table.procs.get_mut(&pid)
                {
                    proc.started = started;
                }
            }
        }
        Some(table)
    }

    pub fn command_line(pid: u32) -> Vec<String> {
        args(pid)
    }

    /// Nothing on Windows writes over its arguments.
    pub fn at_terminal(_pid: u32) -> bool {
        false
    }

    pub fn args(pid: u32) -> Vec<String> {
        process::metadata(pid)
            .map(|m| split_command_line(&m.command_line))
            .unwrap_or_default()
    }

    pub fn cwd(pid: u32) -> Option<String> {
        process::metadata(pid).map(|m| m.cwd)
    }

    pub fn ours() -> HashSet<u32> {
        HashSet::from([std::process::id()])
    }

    pub fn is_island(pid: u32) -> bool {
        let mine = std::env::current_exe().ok();
        mine.is_some() && process::image_path(pid) == mine
    }

    pub fn codex_servers(table: &Table) -> Vec<u32> {
        table
            .procs
            .values()
            .filter(|p| p.name == "codex")
            .filter(|p| args(p.pid).iter().any(|a| a == "app-server"))
            .map(|p| p.pid)
            .collect()
    }

    /// Processes whose parent is gone, started since `since`: Windows keeps
    /// a dead parent's pid, which no process in the table has any more.
    pub fn orphans(table: &Table, since: f64) -> Vec<(u32, f64)> {
        table
            .procs
            .values()
            .filter(|p| p.parent != 0 && table.get(p.parent).is_none())
            .filter_map(|p| process::started_at(p.pid).map(|started| (p.pid, started)))
            .filter(|(_, started)| *started >= since)
            .collect()
    }

    /// The ports each process listens on, IPv4 and IPv6: the TCP table
    /// is one call, so it is read whole.
    pub fn listening(_pids: &[u32]) -> HashMap<u32, Vec<u16>> {
        use windows::Win32::NetworkManagement::IpHelper::{
            GetExtendedTcpTable, MIB_TCP6TABLE_OWNER_PID, MIB_TCPTABLE_OWNER_PID,
            TCP_TABLE_OWNER_PID_LISTENER,
        };
        const AF_INET: u32 = 2;
        const AF_INET6: u32 = 23;
        let read = |family: u32| -> Option<Vec<u8>> {
            unsafe {
                let mut size = 0u32;
                let _ = GetExtendedTcpTable(
                    None,
                    &mut size,
                    false,
                    family,
                    TCP_TABLE_OWNER_PID_LISTENER,
                    0,
                );
                let mut buf = vec![0u8; size as usize + 4096];
                size = buf.len() as u32;
                (GetExtendedTcpTable(
                    Some(buf.as_mut_ptr().cast()),
                    &mut size,
                    false,
                    family,
                    TCP_TABLE_OWNER_PID_LISTENER,
                    0,
                ) == 0)
                    .then_some(buf)
            }
        };
        let mut out: HashMap<u32, Vec<u16>> = HashMap::new();
        if let Some(buf) = read(AF_INET) {
            unsafe {
                let table = &*(buf.as_ptr() as *const MIB_TCPTABLE_OWNER_PID);
                let rows =
                    std::slice::from_raw_parts(table.table.as_ptr(), table.dwNumEntries as usize);
                for row in rows {
                    let port = u16::from_be((row.dwLocalPort & 0xFFFF) as u16);
                    out.entry(row.dwOwningPid).or_default().push(port);
                }
            }
        }
        if let Some(buf) = read(AF_INET6) {
            unsafe {
                let table = &*(buf.as_ptr() as *const MIB_TCP6TABLE_OWNER_PID);
                let rows =
                    std::slice::from_raw_parts(table.table.as_ptr(), table.dwNumEntries as usize);
                for row in rows {
                    let port = u16::from_be((row.dwLocalPort & 0xFFFF) as u16);
                    out.entry(row.dwOwningPid).or_default().push(port);
                }
            }
        }
        out
    }

    /// The ports on this computer the `pids` are connected to.
    pub fn connected(pids: &[u32]) -> Vec<u16> {
        use windows::Win32::NetworkManagement::IpHelper::{
            GetExtendedTcpTable, MIB_TCP6TABLE_OWNER_PID, MIB_TCPTABLE_OWNER_PID,
            TCP_TABLE_OWNER_PID_CONNECTIONS,
        };
        const AF_INET: u32 = 2;
        const AF_INET6: u32 = 23;
        let read = |family: u32| -> Option<Vec<u32>> {
            unsafe {
                let mut size = 0u32;
                let table = TCP_TABLE_OWNER_PID_CONNECTIONS;
                let _ = GetExtendedTcpTable(None, &mut size, false, family, table, 0);
                // Whole words, so the rows are read where they may be.
                let mut buf = vec![0u32; size as usize / 4 + 1024];
                size = (buf.len() * 4) as u32;
                let into = Some(buf.as_mut_ptr().cast());
                (GetExtendedTcpTable(into, &mut size, false, family, table, 0) == 0).then_some(buf)
            }
        };
        let port = |raw: u32| u16::from_be((raw & 0xFFFF) as u16);
        let mut out = Vec::new();
        if let Some(buf) = read(AF_INET) {
            unsafe {
                let table = &*(buf.as_ptr() as *const MIB_TCPTABLE_OWNER_PID);
                let rows =
                    std::slice::from_raw_parts(table.table.as_ptr(), table.dwNumEntries as usize);
                for row in rows {
                    if pids.contains(&row.dwOwningPid) && row.dwRemoteAddr & 0xFF == 127 {
                        out.push(port(row.dwRemotePort));
                    }
                }
            }
        }
        if let Some(buf) = read(AF_INET6) {
            unsafe {
                let table = &*(buf.as_ptr() as *const MIB_TCP6TABLE_OWNER_PID);
                let rows =
                    std::slice::from_raw_parts(table.table.as_ptr(), table.dwNumEntries as usize);
                for row in rows {
                    let peer = std::net::Ipv6Addr::from(row.ucRemoteAddr);
                    if pids.contains(&row.dwOwningPid) && peer.is_loopback() {
                        out.push(port(row.dwRemotePort));
                    }
                }
            }
        }
        out
    }

    /// Ends each process, children first; Windows has no polite signal for
    /// a console program, so the first pass ends them as the second does.
    pub fn terminate(marks: &[(u32, f64)], _force: bool) {
        use windows::Win32::Foundation::CloseHandle;
        use windows::Win32::System::Threading::{OpenProcess, PROCESS_TERMINATE, TerminateProcess};
        for (pid, started) in marks.iter().rev() {
            // The pid must still be the process that was listed.
            if process::started_at(*pid).is_none_or(|now| (now - started).abs() >= 1.0) {
                continue;
            }
            unsafe {
                if let Ok(handle) = OpenProcess(PROCESS_TERMINATE, false, *pid) {
                    let _ = TerminateProcess(handle, 1);
                    let _ = CloseHandle(handle);
                }
            }
        }
    }
}

// MARK: Elsewhere (the Mac build is only for designing)

#[cfg(not(any(windows, target_os = "linux")))]
mod platform {
    use std::collections::{HashMap, HashSet};

    use super::Table;

    pub fn table(_roots: &[u32]) -> Option<Table> {
        None
    }
    pub fn command_line(_pid: u32) -> Vec<String> {
        Vec::new()
    }
    pub fn at_terminal(_pid: u32) -> bool {
        false
    }

    pub fn args(_pid: u32) -> Vec<String> {
        Vec::new()
    }
    pub fn cwd(_pid: u32) -> Option<String> {
        None
    }
    pub fn ours() -> HashSet<u32> {
        HashSet::new()
    }
    pub fn is_island(_pid: u32) -> bool {
        false
    }
    pub fn codex_servers(_table: &Table) -> Vec<u32> {
        Vec::new()
    }
    pub fn orphans(_table: &Table, _since: f64) -> Vec<(u32, f64)> {
        Vec::new()
    }
    pub fn listening(_pids: &[u32]) -> HashMap<u32, Vec<u16>> {
        HashMap::new()
    }
    pub fn connected(_pids: &[u32]) -> Vec<u16> {
        Vec::new()
    }
    pub fn terminate(_marks: &[(u32, f64)], _force: bool) {}
}

#[cfg(test)]
mod tests {
    use super::*;

    fn words(line: &str) -> Vec<String> {
        line.split(' ').map(str::to_owned).collect()
    }

    fn proc(pid: u32, parent: u32, name: &str, started: f64) -> Proc {
        Proc {
            pid,
            parent,
            name: name.into(),
            started,
        }
    }

    /// An agent (10) with an MCP server, a sandboxed shell running `npm run
    /// dev` under vite, a shell of a second ago and one running the island.
    fn agent_table() -> (Table, HashMap<u32, Vec<String>>) {
        let table = Table::new(vec![
            proc(10, 1, "claude", 100.0),
            proc(11, 10, "node", 101.0),
            proc(12, 10, "bash", 150.0),
            proc(13, 12, "node", 150.5),
            proc(14, 13, "sh", 151.0),
            proc(15, 14, "node", 151.2),
            proc(16, 10, "bwrap", 160.0),
            proc(17, 16, "bash", 160.1),
            proc(18, 17, "python3", 160.2),
            proc(19, 10, "bash", 199.0),
            proc(20, 19, "sleep", 199.1),
            proc(21, 10, "sh", 170.0),
            proc(22, 21, "openbar-windows", 170.1),
            // A stranger that reused a pid under the agent.
            proc(23, 10, "bash", 90.0),
            // A shell that handed itself to its program, and a late MCP server.
            proc(24, 10, "npm", 180.0),
            proc(25, 24, "node", 180.3),
            proc(26, 10, "node", 185.0),
            proc(27, 10, "caffeinate", 186.0),
        ]);
        let args = HashMap::from([
            (11, words("node /home/me/.npm/_npx/1/mcp-server-trello")),
            (12, words("/usr/bin/bash -c npm run dev")),
            (13, words("npm run dev")),
            (14, words("sh -c vite")),
            (15, words("node /work/app/node_modules/.bin/vite")),
            (
                16,
                words("bwrap --ro-bind / / bash -lc python3 -m http.server 8000"),
            ),
            (17, words("bash -lc python3 -m http.server 8000")),
            (18, words("python3 -m http.server 8000")),
            (19, words("bash -c sleep 30")),
            (20, words("sleep 30")),
            (21, words("sh -c /opt/openbar/openbar-windows --hook")),
            (22, words("/opt/openbar/openbar-windows --hook")),
            (23, words("bash -c whoami")),
            (24, words("npm run storybook")),
            (
                25,
                words("node /work/app/node_modules/.bin/storybook dev -p 6006"),
            ),
            (
                26,
                words("node /home/me/servers/github-mcp-server/index.js"),
            ),
            (27, words("caffeinate -i -t 300")),
        ]);
        (table, args)
    }

    #[test]
    fn a_shell_counts_only_when_it_runs_a_command() {
        assert!(runs_command(&words("bash -c ls")));
        assert!(runs_command(&words("bash -lc ls")));
        assert!(runs_command(&words("cmd.exe /d /s /c npm run dev")));
        assert!(runs_command(&words("pwsh -NoProfile -Command npm run dev")));
        assert!(!runs_command(&words("bash --login")));
        assert!(!runs_command(&words("bash script.sh")));
        assert!(!runs_command(&words("zsh -i")));
    }

    #[test]
    fn a_program_is_named_by_its_script() {
        assert_eq!(
            label(&words("node /work/app/node_modules/.bin/vite --port 5173")).unwrap(),
            "vite --port 5173"
        );
        assert_eq!(
            label(&words(
                "/usr/bin/node /usr/lib/node_modules/npm/bin/npm-cli.js run dev"
            ))
            .unwrap(),
            "npm run dev"
        );
        assert_eq!(
            label(&words("/usr/bin/python3 -m http.server 8000")).unwrap(),
            "python3 -m http.server 8000"
        );
        assert_eq!(
            label(&split_command_line(
                r#""C:\Program Files\nodejs\node.exe" "C:\work\app\node_modules\next\dist\bin\next" dev"#
            ))
            .unwrap(),
            "next dev"
        );
        let long = format!("server {}", "x".repeat(300));
        assert_eq!(label(&words(&long)).unwrap().chars().count(), 120);
    }

    #[test]
    fn claude_codes_wrapped_command_reads_as_typed() {
        let args = vec![
            "/usr/bin/bash".into(),
            "-c".into(),
            "source /home/me/.claude/shell-snapshots/snapshot-bash-1.sh 2>/dev/null || true && eval 'while true; do date; sleep 5; done' < /dev/null && pwd -P >| /tmp/claude-ab-cwd".into(),
        ];
        assert_eq!(
            shell_command(&args).unwrap(),
            "while true; do date; sleep 5; done"
        );
        assert_eq!(shell_command(&words("sh -c sleep 30")).unwrap(), "sleep 30");
    }

    #[test]
    fn the_agents_commands_are_found_and_its_helpers_left_out() {
        let (table, args) = agent_table();
        let args = |pid: u32| args.get(&pid).cloned().unwrap_or_default();
        let ours = |pid: u32| pid == 22;
        let ports = |members: &[u32]| -> Vec<u16> {
            members
                .iter()
                .flat_map(|pid| match pid {
                    15 => vec![5173, 5173, 24678],
                    18 => vec![8000],
                    25 => vec![6006],
                    11 => vec![9999],
                    _ => vec![],
                })
                .collect()
        };
        let found = find(&table, 10, 200.0, &args, &ours, &ports);
        let tasks: Vec<(&str, &[u16])> = found
            .iter()
            .map(|f| (f.task.command.as_str(), f.task.ports.as_slice()))
            .collect();
        assert_eq!(
            tasks,
            vec![
                ("npm run dev", &[5173, 24678][..]),
                ("python3 -m http.server 8000", &[8000][..]),
                ("npm run storybook", &[6006][..]),
            ]
        );
        assert_eq!(found[0].members, vec![12, 13, 14, 15]);
        assert_eq!(found[0].task.id, "12:150");
        // Once a second shell is old enough, it is listed too.
        let later = find(&table, 10, 210.0, &args, &ours, &ports);
        assert_eq!(later.len(), 4);
        assert_eq!(later[3].task.command, "sleep 30");
    }

    /// Claude Code on Windows: Git Bash's launcher, its MSYS bash with a
    /// console host started first, the command's bash, then the program.
    #[test]
    fn a_windows_console_host_is_never_the_command() {
        let table = Table::new(vec![
            proc(8200, 1, "claude", 100.0),
            proc(8201, 8200, "conhost", 160.0),
            proc(5792, 8200, "bash", 150.0),
            proc(4944, 5792, "bash", 150.0),
            proc(4680, 4944, "conhost", 150.0),
            proc(2476, 4944, "bash", 151.0),
            proc(5408, 2476, "node", 151.0),
        ]);
        let args = HashMap::from([
            (5792, words("bash.exe -c npm run dev")),
            (4944, words("bash.exe -c npm run dev")),
            (4680, words(r"\??\C:\WINDOWS\system32\conhost.exe 0x4")),
            (2476, words("bash.exe -c npm run dev")),
            (5408, words("node.exe server.js 8522")),
        ]);
        let args = |pid: u32| args.get(&pid).cloned().unwrap_or_default();
        let ports = |members: &[u32]| -> Vec<u16> {
            members
                .iter()
                .flat_map(|pid| if *pid == 5408 { vec![8522] } else { vec![] })
                .collect()
        };
        let found = find(&table, 8200, 200.0, &args, &|_| false, &ports);
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].task.command, "node server.js 8522");
        assert_eq!(found[0].task.ports, vec![8522]);
    }

    /// Claude Code (10) runs `npm run dev` through Git Bash on Windows: its
    /// launcher (11) starts MSYS bash (12), which forks through a process
    /// that is gone (99), leaving bash (40) and what it runs (npm, cmd,
    /// node) outside the tree.
    #[test]
    fn a_git_bash_fork_goes_back_under_its_shell() {
        let mut table = Table::new(vec![
            proc(10, 1, "claude", 100.0),
            proc(11, 10, "bash", 150.0),
            proc(12, 11, "bash", 150.02),
            proc(13, 12, "conhost", 150.04),
            proc(40, 99, "bash", 150.2),
            proc(41, 40, "bash", 151.1),
            proc(42, 41, "node", 151.15),
            proc(43, 42, "cmd", 153.7),
            proc(44, 43, "node", 153.75),
            // Another session's shell in another folder, newer than 12.
            proc(20, 10, "bash", 150.1),
            proc(21, 20, "bash", 150.12),
            // Someone's own Git Bash, in another folder, at the same time.
            proc(50, 98, "bash", 150.3),
            // One in the same folder, but long after any shell.
            proc(60, 97, "bash", 400.0),
        ]);
        let folders: HashMap<u32, &str> = HashMap::from([
            (11, "C:\\w\\app"),
            (12, "C:\\w\\app"),
            (20, "C:\\w\\api"),
            (21, "C:\\w\\api"),
            (40, "C:\\w\\app\\"),
            (50, "C:\\Users\\me"),
            (60, "C:\\w\\app"),
        ]);
        let cwd = |pid: u32| folders.get(&pid).map(|f| f.to_string());
        // Git's launcher (`Git\\bin\\bash.exe`) is not the MSYS runtime.
        let msys = |pid: u32| pid != 11 && pid != 20;
        let adopted = table.adopt_forks(&[40, 50, 60], &cwd, &msys);
        assert_eq!(adopted, vec![40]);
        assert_eq!(table.get(40).unwrap().parent, 12);
        assert_eq!(table.tree(11), vec![11, 12, 13, 40, 41, 42, 43, 44]);
        let args: HashMap<u32, Vec<String>> = HashMap::from([
            (11, words("bash -c -l \"eval 'npm run dev'\"")),
            (
                42,
                words("node C:\\nodejs\\node_modules\\npm\\bin\\npm-cli.js run dev"),
            ),
        ]);
        let found = find(
            &table,
            10,
            200.0,
            &|pid| args.get(&pid).cloned().unwrap_or_default(),
            &|_| false,
            &|members: &[u32]| {
                if members.contains(&44) {
                    vec![8547]
                } else {
                    Vec::new()
                }
            },
        );
        assert_eq!(
            found.iter().filter(|f| f.task.ports == vec![8547]).count(),
            1
        );
        assert_eq!(found[0].task.command, "npm run dev");
    }

    /// Two commands of one agent in one folder, half a second apart: each
    /// fork goes back under its own shell, not the newer one.
    #[test]
    fn two_git_bash_forks_in_one_folder_keep_their_own_shells() {
        let mut table = Table::new(vec![
            proc(10, 1, "claude", 100.0),
            proc(12, 10, "bash", 150.0),
            proc(40, 99, "bash", 150.2),
            proc(41, 40, "node", 150.3),
            proc(14, 10, "bash", 150.5),
            proc(42, 98, "bash", 150.7),
            proc(43, 42, "node", 150.8),
        ]);
        let cwd = |_: u32| Some("C:\\w\\app".to_string());
        let adopted = table.adopt_forks(&[42, 40], &cwd, &|_| true);
        assert_eq!(adopted, vec![40, 42]);
        assert_eq!(table.get(40).unwrap().parent, 12);
        assert_eq!(table.get(42).unwrap().parent, 14);
        // `npm run api & npm run web`: one shell, two forks.
        let mut both = Table::new(vec![
            proc(12, 10, "bash", 150.0),
            proc(13, 12, "conhost", 150.01),
            proc(40, 99, "bash", 150.2),
            proc(42, 98, "bash", 150.3),
        ]);
        assert_eq!(both.adopt_forks(&[40, 42], &cwd, &|_| true), vec![40, 42]);
        assert_eq!(both.get(42).unwrap().parent, 12);
        // A shell that already runs a program is not waiting on a fork.
        let mut busy = Table::new(vec![
            proc(12, 10, "bash", 150.0),
            proc(13, 12, "node", 150.1),
            proc(40, 99, "bash", 150.2),
        ]);
        assert!(busy.adopt_forks(&[40], &cwd, &|_| true).is_empty());
    }

    #[test]
    fn a_codex_command_goes_to_the_thread_of_its_folder() {
        let thread = |id, cwd, calls: &[f64]| Thread {
            id,
            cwd,
            calls: calls.to_vec(),
        };
        let threads = [
            thread("a", "/w/app", &[]),
            thread("b", "/w/app/web", &[]),
            thread("c", "/w/api", &[100.0]),
            thread("d", "/w/api/", &[500.0]),
        ];
        assert_eq!(thread_of("/w/app", 0.0, &threads), Some("a"));
        assert_eq!(thread_of("/w/app/docs", 0.0, &threads), Some("a"));
        assert_eq!(thread_of("/w/app/web/src", 0.0, &threads), Some("b"));
        assert_eq!(thread_of("/w/app-two", 0.0, &threads), None);
        assert_eq!(thread_of("/elsewhere", 0.0, &threads), None);
        assert!(!within("/w/app", ""));
        // Two threads in one folder: the one whose call ran the shell.
        assert_eq!(thread_of("/w/api", 501.0, &threads), Some("d"));
        assert_eq!(thread_of("/w/api", 99.0, &threads), Some("c"));
        assert_eq!(thread_of("/w/api", 300.0, &threads), None);
        assert_eq!(thread_of("/w/api", 506.0, &threads), None);
        let both = [
            thread("c", "/w/api", &[500.0]),
            thread("d", "/w/api", &[501.0]),
        ];
        assert_eq!(thread_of("/w/api", 502.0, &both), None);
    }

    #[test]
    fn windows_command_lines_keep_quoted_words_whole() {
        assert_eq!(
            split_command_line(r#""C:\Program Files\Git\bin\bash.exe" -c "npm run dev""#),
            vec![
                r"C:\Program Files\Git\bin\bash.exe".to_owned(),
                "-c".into(),
                "npm run dev".into()
            ]
        );
        assert_eq!(base_name(r"C:\Windows\System32\cmd.exe"), "cmd");
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn linux_listening_sockets_and_stat_lines_are_read() {
        let tcp = "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n   0: 0100007F:1F40 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 4242 1 0 100 0 0 10 0\n   1: 0100007F:9C40 0100007F:1F40 01 00000000:00000000 00:00000000 00000000  1000        0 4343 1 0 100 0 0 10 0\n";
        let mut inodes = HashMap::new();
        platform::listen_inodes(tcp, &mut inodes);
        assert_eq!(inodes, HashMap::from([(4242, 8000)]));
        let stat = "4321 (my (odd) name) S 4000 4321 4321 0 -1 4194304 0 0 0 0 0 0 0 0 20 0 1 0 987654 0 0";
        assert_eq!(
            platform::parse_stat(stat),
            Some(("my (odd) name".into(), 4000, 987654))
        );
    }

    /// A real server under a real shell, as an agent would leave it: found
    /// with its port, then stopped with everything under the shell.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_real_server_is_found_with_its_port_and_stopped() {
        use std::process::{Command, Stdio};
        if Command::new("python3").arg("--version").output().is_err() {
            return;
        }
        let mut shell = Command::new("sh")
            .args([
                "-c",
                "python3 -m http.server --bind 127.0.0.1 0 >/dev/null 2>&1; true",
            ])
            .stdin(Stdio::null())
            .spawn()
            .unwrap();
        let me = std::process::id();
        let mut found = Vec::new();
        for _ in 0..50 {
            std::thread::sleep(std::time::Duration::from_millis(100));
            let table = platform::table(&[me]).unwrap();
            let listening = platform::listening(&table.tree(me));
            let ports = |members: &[u32]| -> Vec<u16> {
                members
                    .iter()
                    .flat_map(|pid| listening.get(pid).cloned().unwrap_or_default())
                    .collect()
            };
            found = find(
                &table,
                me,
                super::super::service::now() + 10.0,
                &platform::args,
                &|_| false,
                &ports,
            )
            .into_iter()
            .filter(|f| f.shell == shell.id())
            .collect();
            if found.first().is_some_and(|f| !f.task.ports.is_empty()) {
                break;
            }
        }
        let item = found.first().expect("the shell is found");
        assert!(item.task.command.starts_with("python3 -m http.server"));
        let port = item.task.ports[0];
        assert!(std::net::TcpStream::connect(("127.0.0.1", port)).is_ok());
        let table = platform::table(&[me]).unwrap();
        let marks: Vec<(u32, f64)> = item
            .members
            .iter()
            .filter_map(|pid| table.get(*pid).map(|p| (p.pid, p.started)))
            .collect();
        platform::terminate(&marks, false);
        let _ = shell.wait();
        for _ in 0..50 {
            if std::net::TcpStream::connect(("127.0.0.1", port)).is_err() {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
        assert!(std::net::TcpStream::connect(("127.0.0.1", port)).is_err());
    }

    /// A stand-in agent: `sh` running `script`, with a session of its own.
    #[cfg(target_os = "linux")]
    fn agent(script: &str, folder: &std::path::Path) -> (std::process::Child, Session) {
        use std::process::{Command, Stdio};
        let child = Command::new("sh")
            .args(["-c", script])
            .current_dir(folder)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let mut session = super::super::sample::waiting(1, "/home/me", 0.0);
        session.id = format!("stand-in-{}", child.id());
        session.pid = child.id() as i32;
        session.cwd = folder.to_string_lossy().into_owned();
        session.provider = Provider::Claude;
        session.phase = super::super::models::SessionPhase::Idle;
        session.remote = None;
        session.origin = None;
        (child, session)
    }

    #[cfg(target_os = "linux")]
    fn until(mut ready: impl FnMut() -> bool) -> bool {
        for _ in 0..80 {
            if ready() {
                return true;
            }
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
        false
    }

    #[cfg(target_os = "linux")]
    fn python() -> bool {
        std::process::Command::new("python3")
            .arg("--version")
            .output()
            .is_ok()
    }

    /// The agent exits and its server runs on: the server stays the
    /// session's, with Stop, until it ends.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_server_stays_its_sessions_after_the_agent_exits() {
        if !python() {
            return;
        }
        let folder = std::env::temp_dir().join(format!("openbar-running-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let (mut owner, session) = agent(
            "sh -c 'python3 -m http.server --bind 127.0.0.1 0 >/dev/null 2>&1; true' & wait",
            &folder,
        );
        let later = || super::super::service::now() + 10.0;
        let mut items = Vec::new();
        assert!(until(|| {
            items = scan(std::slice::from_ref(&session), &[], later());
            items.first().is_some_and(|i| !i.task.ports.is_empty())
        }));
        assert!(!items[0].task.guess);
        let shell = items[0].shell;
        unsafe { libc::kill(owner.id() as i32, libc::SIGKILL) };
        let _ = owner.wait();
        // The registry drops the session and it stays as ended; what it
        // left is still its own.
        let gone = [ended(&session, later())];
        let kept = scan(&gone, &items, later());
        assert_eq!(kept.len(), 1);
        assert_eq!(kept[0].shell, shell);
        assert_eq!(kept[0].session, session.id);
        assert_eq!(kept[0].task.ports, items[0].task.ports);
        // A session no longer listed at all lets it go.
        assert!(scan(&[], &items, later()).is_empty());
        stop_tree(shell);
        assert!(until(|| scan(&gone, &kept, later()).is_empty()));
        let _ = std::fs::remove_dir_all(&folder);
    }

    /// Ends `shell` and everything under it.
    #[cfg(target_os = "linux")]
    fn stop_tree(shell: u32) {
        let table = platform::table(&[shell]).unwrap();
        let marks: Vec<(u32, f64)> = table
            .tree(shell)
            .iter()
            .filter_map(|pid| table.get(*pid).map(|p| (p.pid, p.started)))
            .collect();
        platform::terminate(&marks, false);
    }

    /// After the agent exits, a guess stays beside a command it tracked, but
    /// never keeps the session listed by itself: it may be the person's own.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_guess_stays_only_beside_what_the_agent_left() {
        if !python() {
            return;
        }
        let folder = std::env::temp_dir().join(format!("openbar-both-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let (mut owner, session) = agent(
            "sh -c 'python3 -m http.server --bind 127.0.0.1 0 >/dev/null 2>&1; true' & \
             sleep 1.5; sh -c 'nohup python3 -m http.server --bind 127.0.0.1 0 >/dev/null 2>&1 &'; wait",
            &folder,
        );
        let later = || super::super::service::now() + 10.0;
        let mut items = Vec::new();
        let found = until(|| {
            items = scan(std::slice::from_ref(&session), &[], later());
            items.iter().any(|i| i.task.guess)
                && items
                    .iter()
                    .any(|i| !i.task.guess && !i.task.ports.is_empty())
        });
        let tracked = items.iter().find(|i| !i.task.guess).map(|i| i.shell);
        let guess = items.iter().find(|i| i.task.guess).map(|i| i.shell);
        unsafe { libc::kill(owner.id() as i32, libc::SIGKILL) };
        let _ = owner.wait();
        // The registry can list the session a moment longer, its agent gone.
        let lagging = scan(std::slice::from_ref(&session), &items, later());
        let gone = [ended(&session, later())];
        let both = scan(&gone, &lagging, later());
        if let Some(shell) = tracked {
            stop_tree(shell);
        }
        let alone = until(|| scan(&gone, &both, later()).is_empty());
        if let Some(pid) = guess {
            unsafe { libc::kill(pid as i32, libc::SIGTERM) };
        }
        let _ = std::fs::remove_dir_all(&folder);
        assert!(
            found,
            "both found: {:?}",
            items.iter().map(|i| &i.task).collect::<Vec<_>>()
        );
        assert_eq!(
            lagging.len(),
            2,
            "both kept while the session outlives its agent"
        );
        assert_eq!(both.len(), 2, "both kept once the agent exited");
        assert!(both.iter().any(|i| i.task.guess && Some(i.shell) == guess));
        assert!(alone, "the guess alone keeps nothing");
    }

    /// A server started with `nohup … &` leaves the agent's tree at once: found
    /// by its folder and port, as a guess with no Stop.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_server_that_left_the_tree_is_a_guess() {
        if !python() {
            return;
        }
        let folder = std::env::temp_dir().join(format!("openbar-nohup-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let (mut owner, session) = agent(
            "sleep 1.5; sh -c 'nohup python3 -m http.server --bind 127.0.0.1 0 >/dev/null 2>&1 &'; sleep 30",
            &folder,
        );
        let later = || super::super::service::now() + 10.0;
        let mut items = Vec::new();
        let found = until(|| {
            items = scan(std::slice::from_ref(&session), &[], later());
            items.iter().any(|i| i.task.guess)
        });
        let server = items.iter().find(|i| i.task.guess).map(|i| i.shell);
        // The server, whatever happened, is ended.
        if let Some(pid) = server {
            unsafe { libc::kill(pid as i32, libc::SIGTERM) };
        }
        unsafe { libc::kill(owner.id() as i32, libc::SIGKILL) };
        let _ = owner.wait();
        let _ = std::fs::remove_dir_all(&folder);
        assert!(
            found,
            "found as a guess: {:?}",
            items.iter().map(|i| &i.task).collect::<Vec<_>>()
        );
        let guess = items.iter().find(|i| i.task.guess).unwrap();
        assert!(guess.task.command.starts_with("python3 -m http.server"));
        assert!(!guess.task.ports.is_empty());
        // The agent's own process is never one.
        assert!(!items.iter().any(|i| i.shell == session.pid as u32));
        // Another folder's session does not get it.
        let mut elsewhere = session.clone();
        elsewhere.cwd = "/".into();
        assert!(
            !scan(&[elsewhere], &[], later())
                .iter()
                .any(|i| i.task.guess)
        );
    }

    #[test]
    fn an_ended_session_rests_with_nothing_to_answer() {
        let mut last = super::super::sample::waiting(1, "/home/me", 50.0);
        last.can_stop = true;
        last.wait_seen = Some(60.0);
        let ended = ended(&last, 100.0);
        assert_eq!(ended.ended, Some(100.0));
        assert_eq!(ended.phase, super::super::models::SessionPhase::Idle);
        assert!(ended.permission.is_none() && !ended.can_stop && !ended.accepts_replies);
        assert_eq!(ended.pid, 0);
        assert!(
            ended.wait_seen.is_none()
                && ended.limit_stop.is_none()
                && ended.auto_continue.is_none()
        );
        // Kept once more, it keeps when it ended.
        assert_eq!(super::ended(&ended, 200.0).ended, Some(100.0));
    }
}
