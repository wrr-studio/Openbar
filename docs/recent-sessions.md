# Recent sessions

Sessions leave the island when they end. **Recent** keeps the ones that ended in the last 14 days, so you can pick one up again without remembering its folder or typing `claude --resume` (#332). It works the same on the Mac, Windows and Linux.

## Where it is

The clock next to the grouping switch in the Sessions band swaps the running sessions for Recent, and back. It shows only when something ended in the window.

- The newest session sits on top in a large card, with **Resume** first.
- The rest follow the grouping switch (one list, by project or by agent), newest first.
- A row shows the agent's mark with how the session ended at its foot (✓ finished, ■ stopped by you, a gauge for the plan's limit, nothing when it closed mid-turn), its name, the branch or worktree, the account when more than one is in use, and how long ago it ended.
- ▶ on a row resumes it. Pressing the row opens a tray with the rest: Resume in background, Fork, Open folder, Copy resume command and Hide. The tray names the action under the pointer.
- Search matches the project, the branch and the name the row shows.
- The bin clears the list. It asks once more ("Clear 7") before it does.
- Escape goes back to the running sessions.

Settings → Sessions has a switch for Recent and how far back it goes: 1, 3, 7, 14, 30, 60 or 90 days.

## Names and privacy

Recent follows **Show previews** like the rest of Sessions:

1. A name you gave the session in Openbar.
2. A name you gave it in Claude Code (`claude -n`, `/rename`) or Grok CLI (`/rename`).
3. With previews on only: Claude Code's own title for the conversation, Codex's thread name (Codex writes it from your first prompt), Grok CLI's title or the first prompt itself.
4. Otherwise the agent and the time it started, such as `Claude Code · 16:33`. The project is in the group's header.

Search only finds what a row shows. With previews off, a word that is only in a prompt matches nothing.

## What each agent supports

Checked on 2026-12-03 with Claude Code 2.1.318 and codex-cli 0.170.0, against real sessions, and on 2026-12-22 with Grok CLI 1.0.116 (its flags and its session files).

| | Claude Code | Codex | Grok CLI | Other agents |
|---|---|---|---|---|
| Listed | every config folder (#216): `projects/<folder>/<id>.jsonl` | `$CODEX_HOME/sessions/…/rollout-*.jsonl`, plus the homes in Settings → AI Agents → Codex accounts | `~/.grok/sessions/<folder>/<id>/summary.json` (or `GROK_HOME`) | not yet |
| Resume | `claude --resume <id>` in your terminal | `codex resume <id>` in your terminal | `grok --resume=<id>` in your terminal | |
| Resume in background | `claude --bg --resume <id>`; it shows up as a background session waiting for your reply | threads the island started through Codex's app server: `thread/resume`, then a turn with the message the tray asks for | no: Grok CLI has no background sessions | |
| Fork | `claude --resume <id> --fork-session`, plus `--worktree <name>-fork` when the session had its own worktree or [another agent uses the folder](session-worktrees.md#when-a-folder-is-in-use) | `codex fork <id>` in the same folder | `grok --resume=<id> --fork-session` in the same folder | |
| Copy resume command | `cd <folder> && [CLAUDE_CONFIG_DIR=…] claude --resume <id>` | `cd <folder> && [CODEX_HOME=…] codex resume <id>` | `cd <folder> && grok --resume=<id>` | |

On Windows the copied command is PowerShell: `Set-Location -LiteralPath '<folder>'; claude '--resume' '<id>'`, with `$env:` for the folder variable.

Left out on purpose: sessions still running, `claude -p` and `codex exec` runs (no one typed in them), subagents and side conversations, sessions where nothing was ever typed, and sessions on remote hosts or in containers (their files aren't on this machine). Other agents keep their own stores and resume flags. They get a row here once each one is checked.

### What we found while checking

- Grok says in `summary.json` what made a session (`session_kind`). Recent leaves out `headless` (`grok -p`), `subagent…` and `hidden` ones, as Grok's own picker does, and those with `num_messages` 0: one only opened and closed again already has two chat messages of Grok's own. The file doesn't say how the last turn ended, so a Grok row shows no ending. Its time is `last_active_at`: `updated_at` also moves when a session is only renamed.
- `claude --resume <id>` works from any folder and the session moves to that folder. Recent always starts it in the folder the session last worked in.
- `claude --bg --resume <id>` with no other flag wakes the same session in the background, idle until you reply. With any other flag, a session that ran in the background before starts as a copy with a new id, so Recent passes none.
- `claude --resume <id> --fork-session --worktree <name>` makes the new worktree and keeps the whole history.
- Claude Code removes a worktree with no changes when its session exits. Recent then shows **Worktree removed** with **Recreate** (`git worktree add` on the branch when it is still there, else a new one from `HEAD`, with the repository's [ignored files](session-worktrees.md#copied-files) copied in again) and **Main folder**.
- `codex resume <id>` from another folder asks which folder to use, so Recent opens it in the session's own folder.
- Codex's app-server daemon needs its standalone install in `$CODEX_HOME/packages/standalone`.

## How it reads

Only the first 64 KB and the last 256 KB of each file are read: transcripts can run to hundreds of megabytes. The start gives the folder and the first prompt, the end gives the last folder and branch, the names, when it ended and how. A file is read again only when its size or time changes, and only files changed inside the window are opened at all.

Recent never writes to the agents' folders. Hide and Clear live in Openbar's own settings: hidden sessions by key (at most 500), Clear as a time before which nothing shows. Both stay out of settings backups on the Mac.

Code: `Services/ClaudeSessions/RecentSessions.swift` and `UI/Notch/NotchRecentSessionsView.swift` on the Mac; `windows/src-tauri/src/sessions/recent.rs`, `windows/src/sessions/recent.ts`, `recentStore.ts` and `RecentSessions.tsx` on Windows and Linux. Both read the same cases in `windows/src-tauri/src/sessions/recent_cases/`.
