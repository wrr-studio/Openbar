# Permission queue

Issue #269. When more than one permission ask waits, the Sessions list opens
with all of them in one queue instead of one card at a time. On Mac, Windows
and Linux.

## What you see

- "3 waiting" on top, then one row per ask: the session, the tool, and the
  command or file on one line. A session that asks several things at once
  (Claude Code's subagents, a Codex thread and its subagents) gets a row for
  each.
- A session in the queue is not listed again below it (#616). It goes back to
  its place in the list once none of its asks are left in the queue, so the
  sessions at work stay in sight. A session that waits on something the island
  can't answer has no row in the queue and stays in the list. Grouped by
  project or agent, a group whose sessions are all in the queue isn't drawn,
  and a script's notice filed in it moves to the top.
- A row also says the project and how long that ask has waited, in the list's
  style. The branch is in its tooltip and its screen reader label. A right-click
  or the ⋯ in the clock's place (Tab reaches it) opens the menu that mutes and
  hides the session. An agent team's teammates hang under their lead's first
  row.
- Where a row is short of room the wait turns from words into a clock, then the
  tool gives way and goes when only a letter or two would fit, then the
  project, then the name. On the Mac's narrowest islands the project and the
  reason get a line of their own instead. The reason Allow all leaves the ask
  out is never cut.
- Each row has its own Deny, Always and Allow. Always does what it does on the
  card: Claude Code's "don't ask again" rules, OpenCode's and Vibe's
  session-wide allow, and Codex's Always for the rest of the turn.
- A question, a plan, or a command that has to be read in full first (#224)
  shows Review instead. Review, or a click on the row, opens the session's
  page on that ask, even when it waits behind another one.
- **Allow all** allows only the asks that look safe. The rest stay in the
  queue, each with a short reason.
- A new ask joins at the bottom. It never moves the row or the page you are
  reading. When the island opens because of a new ask and more than one is
  waiting, it opens on the queue.
- While another app is in front, the island doesn't open over it. A notice
  names the session and what it asks for, on every desktop, so an ask from a
  terminal on another desktop or behind that app isn't missed (#594). Asks
  that come together share one notice ("3 sessions waiting"), and so does one
  that comes while another's notice is still up. Clicking it opens the
  session, or the queue. Back at the desktop or in Openbar, the island opens
  on what still waits, once per ask (#382); set not to open by itself, it
  shows no second notice.
- An ask gets no notice when the session's own terminal tab is in front
  ([how that is told](terminal-hosts.md#which-tab-is-in-front-210)), when the
  away card or the open list names the session already, when the session is
  muted, or during quiet hours that hold asks back. With the sessions only in
  the menu bar or the tray, the icon tells of it instead.
- Where a notice would go unseen, the ask waits for the moment one can show:
  after the lock screen, a full-screen app the island hides for, or another
  page open in the island. With the island hidden until hover and set not to
  show activity, that is the desktop. A question from
  [`openbar ask`](island-protocol.md) waits the same way.

Rows only list asks the island can answer: Claude Code's, Codex's, those of
the agents whose hook or plugin the island holds, and those it answers with
keys in the agent's own terminal (Grok CLI, Factory Droid, Gemini CLI,
Copilot CLI and others, where the terminal takes keys). Asks the island
can't answer stay in the agent.

## What Allow all leaves out

The check lives in `PermissionRisk.swift` (Mac) and `sessions/risk.rs`
(Windows and Linux). Both run the same cases from
`windows/src-tauri/src/sessions/risk_cases.json`. It is a list of what looks
dangerous, not a sandbox, and anything it can't place counts as risky.

| Reason on the row | What triggers it |
| --- | --- |
| Your settings ask first | A `permissions.deny` or `permissions.ask` rule in Claude Code's managed, account or project settings matches (`Bash(git push:*)`, `Read(./.env)`, `WebFetch(domain:…)`, `mcp__server`). |
| Deletes files | `rm`, `rmdir`, `del`, `Remove-Item`, `find -delete`, `git clean`, `git reset --hard`, `git restore`, a file change that deletes. |
| Outside the project | A read, write, redirect (`>`, `tee`), copy target, `cd` or `git -C` outside the session's folder, after `~`, `..` and symlinks. A session in the home folder or `/` has no project to stay in. |
| Uses the network | `curl`, `wget`, `ssh`, `git push/pull/fetch/clone`, `gh`, `npx`, package installs, `Invoke-WebRequest`, WebFetch, WebSearch. |
| Changes the system | `sudo`, `chmod`, `chown`, `kill`, `launchctl`, `systemctl`, `reg`, global npm installs, Codex asking for more sandbox access. |
| Runs code it builds | `eval`, `source`, a pipe into a shell or interpreter, `python -c`, `node -e`. A shell's own `-c` script is read like any other command. |
| Unfamiliar tool | Any tool the island doesn't know, MCP tools included. |
| Not checked yet | An ask published before it was looked at. |

Commands are split at `;`, `&&`, `||`, `|`, newlines, `$(…)` and backticks,
and each part is judged past wrappers like `env`, `nohup`, `xargs` and
`timeout`. Rules are read again at most every 5 seconds. A remote host's
sessions are judged without its settings or symlinks, since those live on the
host.

## How it fits together

- The session snapshot keeps `permission` (the first ask) and adds
  `laterAsks`. Every ask has a `risk`.
- `decide`, `inspect` and Codex's `answer` take any ask the session holds,
  not only the first, so rows can be answered in any order. Each ask waits the
  usual 0.8 s settle delay on its own, and inspection grants are kept for every
  held ask.
- The list below leaves out the sessions of the queue's rows
  (`NotchPermissionQueue.outside`, `outsideQueue` in `queue.ts`), not those in
  the waiting phase.
- As the queue closes, the last ask's session comes back to the list with its
  own Allow and Deny. They wait the settle delay from the moment they show, so
  a click meant for the queue can't answer that row.
- Allow all sends one ordinary `decide(…, allow)` per safe, settled row, so
  each one passes the same checks as a click.

## Tests

- Mac: `./build.sh --test-suite=permission-security` (risk cases, rules,
  links, the queue model), `--test-suite=sessions`, `--test-suite=codex-sessions`.
- Windows/Linux: `cargo test --lib sessions::`, `bun run test`,
  `npm run test:held-requests` (asks over another app, #594) and
  `npm run test:permission-queue` (the island page in headless Chromium:
  five asks, Allow all, an ask behind another, a new ask while a card is open,
  no session shown twice, the narrowest island, the row's menu, and the queue
  closing on its last ask).
