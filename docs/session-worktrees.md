# Session worktrees

A session started from **New session** runs in a git worktree of its own, so several agents on one repository never edit the same checkout. The **Own worktree** switch sits under the first prompt. It is on by default, and the island remembers the choice for each agent.

## How each agent gets one

| Agent | Worktree | Where | Branch |
|---|---|---|---|
| Claude Code (Background and Terminal) | `claude --worktree <name>` | `<repo>/.claude/worktrees/<name>` | `worktree-<name>` |
| Codex (Background and Terminal) | made by Openbar | `<repo>/.openbar/worktrees/<name>` | `openbar/<name>` |
| Gemini CLI, Copilot CLI, OpenCode, Cursor | made by Openbar | `<repo>/.openbar/worktrees/<name>` | `openbar/<name>` |

Openbar makes worktrees itself where the agent has no reliable flag of its own:

- Codex's app-server (`thread/start`, which Background uses) takes no worktree option. `codex --worktree` puts a detached `HEAD` in `~/.codex/worktrees/<id>/<repo>`, which loses commits easily and has no name you chose, so Codex uses Openbar's in both modes.
- Gemini CLI's `--worktree` only works with `experimental.worktrees` turned on. Copilot CLI, OpenCode and `cursor-agent` have none.

Openbar's worktrees start from the last commit (`HEAD`). Claude Code's start from the remote's default branch, or from `HEAD` when its `worktree.baseRef` setting is `head`. Uncommitted changes in your checkout stay there, and the New session page says so.

Openbar adds `/.openbar/` to the repository's own `.git/info/exclude`, never to a shared `.gitignore`, so `git status` stays clean.

## Names

The name comes from the field next to the switch, or from the first prompt (`Fix the login bug` becomes `fix-the-login-bug`, accents folded to ASCII, at most 40 characters), or `session`. A name already used by a worktree folder, a `worktree-*`/`openbar/*` branch, or a session started in the last two minutes gets `-2`, `-3` and so on, so two sessions started at once never collide.

## Setting up a new worktree (#639)

A fresh worktree has no `.env` and no `node_modules`, so an agent often spends its first turn finding out why nothing builds. With **Own worktree** on, New session's Options page has two settings for that. Openbar keeps them per repository, so every folder and worktree of one repository shares them.

### Copied files

Git ignored files that match the list are copied from your main checkout into each new worktree. The list has two parts:

- `.worktreeinclude` at the repository's root, which the team can commit. It uses `.gitignore` syntax, and Claude Code, Conductor and Orca read the same file.
- Your own files or patterns, added on the page. A pattern with `!` in front takes files out of the shared list. `.env` files Openbar finds are offered as dashed chips.

The page shows which files a worktree made now would get. Git does the matching (`git ls-files --ignored` and `git check-ignore`), and tracked or merely untracked files never match. Inside a folder that is ignored as a whole, a pattern has to name the folder or something above it, so `.env` doesn't pull every `.env` out of `node_modules`.

Files are copied with their contents and permissions, never linked, so a session can't change your originals. A file the branch already has is left alone. A copy stops at 20,000 files or 2 GB; dependencies are better installed by the setup command. A listed file that isn't there is skipped, and one that can't be copied stops the start and asks.

### Setup command

One command, such as `npm ci`, that runs in the new worktree before the agent starts. Openbar never runs a script it found in the repository by itself. It offers `scripts.setup` from `orca.yaml` or `conductor.json` and the install command of the lockfile it finds, and runs one only after you pick it.

While the command runs, the session is a row under **Setting up** at the top of Sessions, with the copied files, the time and the end of the output. The agent starts when the command ends with code 0. If it fails, the row keeps the output and asks:

- **Try again** copies the files and runs the command again, with the settings as they are now.
- **Start anyway** starts the agent in the worktree as it is.
- **Cancel** removes the worktree and its branch, unless tracked or new files in it changed. Cancel also works while the command runs, and ends everything the command started.

Openbar quitting ends the command too, and the row asks at the next launch. There is no time limit.

The command runs in `zsh` on the Mac, `bash` on Linux (`sh` without it) and `cmd` on Windows, with your login shell's environment on the Mac and Linux. It gets `OPENBAR_ROOT_PATH` (your checkout), `OPENBAR_WORKTREE_PATH` and `OPENBAR_WORKTREE_NAME`, and the same three under the names Orca and Conductor use, so their scripts work unchanged.

### Claude Code

`claude --worktree` copies `.worktreeinclude` by itself and has no setup command, so with only that file Openbar leaves everything to Claude Code. With your own files or a command, Openbar makes the worktree Claude Code would have made (same folder, branch name and starting commit), sets it up, and `claude --worktree <name>` opens it. `claude rm` removes it like any other.

Two limits: Claude Code's `worktree.symlinkDirectories` and `worktree.sparsePaths` aren't applied to a worktree Openbar made, and with a `WorktreeCreate` hook the hook makes the worktree, so your list and command don't apply and the page says so.

### Where else it applies

- [Scheduled sessions](scheduled-sessions.md) copy and run the same way at their start.
- Reopening a session from [Recent](recent-sessions.md) whose worktree was removed copies the files again, but doesn't run the command.

The settings are in the app's defaults on the Mac (`notchWorktreeSetup`, left out of settings backups) and in `sessions/worktree-setup.json` in Openbar's settings folder on Windows and Linux, for the 100 repositories changed last. The code is `WorktreeSetup.swift` and `worktree_setup.rs`; both run the cases in `worktree_setup_cases.json`.

## In Sessions

- The row shows the worktree name where it used to show the branch. The project still groups under the repository: every `/.claude/worktrees/`, `/.openbar/worktrees/` and `/.gemini/worktrees/` path resolves to the repository it sits in.
- The session page has **Open folder**, **Copy branch**, and for Openbar's own worktrees **Remove worktree** once the session isn't working.
- Diffs, ⌘Y and Open/Reply use the session's own folder, which is the worktree.

- A finished session's page can [commit its work, open a draft pull request, follow its checks and clean up after the merge](session-handoff.md#finishing-the-work).

## Removing

- **Remove** on a Claude Code background session runs `claude rm`, which deletes its worktree when that's safe. When the worktree has uncommitted changes or commits found on no remote, `claude rm` keeps it and Openbar asks: *This worktree has unsaved changes. Remove anyway?* Saying yes drops the uncommitted changes (`claude rm` has no flag for them), then passes the `--discard-unpushed` value `claude rm` printed.
- **Remove worktree** on Openbar's own worktrees runs `git worktree remove` and `git worktree prune`, asking the same question first when there are changes. The `openbar/<name>` branch is kept, so commits made in the worktree survive.
- **Clean up**, on a finished session whose pull request is merged with everything in the worktree, removes the worktree the same way, Claude Code's or Openbar's own, and then deletes its local branch too, as long as the branch hasn't moved and no other checkout is on it.
- Openbar never removes a worktree that neither it nor Claude Code made.

## Folders that aren't repositories

The switch is greyed out with *Not a git repo, so the session runs in the folder.*, and the session starts in the folder as before. A bare repository counts as no checkout.

## Checked (2026-11-06, macOS, Claude Code 2.1.318, Codex 0.164.0)

- `claude --bg --worktree <name>` starts in `<repo>/.claude/worktrees/<name>` and `claude agents` lists it with that `cwd`. A trusted repository's worktree is trusted too.
- `claude rm` on a worktree with changes exits 1 and prints, on standard output, `kept <id> — its worktree is still at …` plus either *uncommitted changes* (no flag) or `--discard-unpushed <commit>@<id>`.
- Two Claude Code sessions and one Codex thread started on one repository each changed the same file in their own worktree; the main checkout stayed unchanged.

Windows runs the same rules (`windows/src-tauri/src/sessions/worktree.rs`) with `git.exe` from `PATH` or Git for Windows' usual folders.
