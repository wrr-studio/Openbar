# Session worktrees

Agents that work on one repository shouldn't edit the same checkout. When you start a session, Openbar looks at the folder you picked: if no other agent uses it, the session starts there. If one does, the session gets a git worktree of its own, a second checkout with its own files and branch. There is no switch for this (#686). **New session**, a [scheduled start](scheduled-sessions.md) and `/new` in Telegram or Discord all decide this way, and so does **Fork** in [Recent](recent-sessions.md) for Claude Code. Resuming a session, and forking one of Codex or Grok CLI, always goes on in the session's own folder.

## When a folder is in use

A folder is in use when another session on this computer is in the same git checkout, in the folder itself or anywhere below it, and one of these is true:

- Its agent is at work: it writes, runs a tool, waits for your answer or has something running in the background, or it stopped at a usage limit and will go on by itself.
- It is done, but files it changed are still uncommitted. Once you commit or discard them, the folder is free.
- It is just starting. A folder is held for a session from Start until the session shows up, for at most two minutes, and then until its first prompt.

It also counts as in use while the branch checked out there is one Openbar made to commit an earlier session's work on, with **Commit** or **Open PR**. Otherwise the next session would add its commits to that branch. New sessions get worktrees that start from the default branch, until you switch the folder back to it.

A resting session with nothing uncommitted doesn't count, and neither do sessions you closed, changes and branches you made yourself, sessions on SSH hosts, in containers and in WSL's own files (one in WSL on a Windows drive does count), or sessions that already have a worktree.

Some folders can't be kept apart, so the session starts there whoever else is in them: one outside a git repository, and a repository without a commit.

Openbar decides when a session starts. If you later write to a session that has been resting in the folder while a new one works there, both agents are in the same files.

## What New session shows

While the folder is free, nothing. While it is in use, step 3 has one line: *Claude uses this folder, so this session gets a copy.* It has two buttons:

- The sliders open [what the copy gets](#setting-up-a-new-worktree-639) before the agent starts. They are only here, so you set them up the first time a session gets a copy.
- **Share folder** starts this one session in the folder anyway, for example when a second agent should review what the first is writing. The next session is decided anew.

The line comes and goes while the page is open, as agents begin and finish their work.

## Where the worktree is

| Agent | Folder | Branch |
|---|---|---|
| Claude Code | `<repo>/.claude/worktrees/<name>` | `worktree-<name>` |
| Codex and every other agent | `<repo>/.openbar/worktrees/<name>` | `openbar/<name>` |

`<repo>` is the main checkout, also when the folder you picked is itself a linked worktree. The exception is a repository without a main checkout (a bare one): there Claude Code looks in the repository's own folder, and the other agents' worktrees go under the checkout you picked.

Openbar makes the worktree. Claude Code's has the folder and branch its own `--worktree` would use, and `claude --worktree <name>` opens it, so `claude rm` removes it like any other. The other agents have no reliable flag of their own:

- Codex's app-server (`thread/start`, which Background uses) takes no worktree option. `codex --worktree` puts a detached `HEAD` in `~/.codex/worktrees/<id>/<repo>`, which loses commits easily and has no readable name.
- Gemini CLI's `--worktree` only works with `experimental.worktrees` turned on. Copilot CLI, OpenCode and `cursor-agent` have none.

Openbar adds `/.openbar/` and `/.claude/worktrees/` to the repository's own `.git/info/exclude`, never to a shared `.gitignore`. `git status` stays clean, and an agent in the folder can't commit another one's worktree by accident.

### Which commit it starts from

The last commit of the branch you have checked out, or that branch's newest commit on its remote when yours is only behind it. Openbar fetches that one branch first, for up to five seconds, and without an answer uses what was fetched last. Your own commits that aren't pushed are always included: when both sides have commits, the worktree starts from yours. Uncommitted changes stay in the folder.

While a branch Openbar made for an earlier session's work is checked out, the same goes for the default branch instead, so the new session doesn't carry that work along.

This is the same for every agent, so Claude Code's `worktree.baseRef` setting doesn't apply to the worktrees Openbar makes.

## Names

The name comes from the first prompt (`Fix the login bug` becomes `fix-the-login-bug`, accents folded to ASCII, at most 40 characters). Without a prompt it is `session`. A name already used by a worktree folder, a `worktree-*`/`openbar/*` branch, or a session started in the last two minutes gets `-2`, `-3` and so on, so two sessions started at once never collide.

## Setting up a new worktree (#639)

A fresh worktree has no `.env` and no `node_modules`, so an agent often spends its first turn finding out why nothing builds. The sliders on New session's line open two settings for that. Openbar keeps them per repository, so every folder and worktree of one repository shares them.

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

A session started from the phone doesn't ask, because nobody is at the computer to answer. When a file can't be copied or the command fails, the agent starts in the worktree as it is.

Openbar quitting ends the command too, and the row asks at the next launch. There is no time limit.

The command runs in `zsh` on the Mac, `bash` on Linux (`sh` without it) and `cmd` on Windows, with your login shell's environment on the Mac and Linux. It gets `OPENBAR_ROOT_PATH` (your checkout), `OPENBAR_WORKTREE_PATH` and `OPENBAR_WORKTREE_NAME`, and the same three under the names Orca and Conductor use, so their scripts work unchanged.

### Claude Code's own settings

Two settings of Claude Code change who makes its worktree:

- With a `WorktreeCreate` hook, the hook makes it. Your list and command don't apply, and the page says so.
- `worktree.symlinkDirectories` and `worktree.sparsePaths` only work in a worktree Claude Code made. With either set, Claude Code makes its own, from the commit it picks, and copies `.worktreeinclude` itself. If you also set your own files or a command, Openbar makes the worktree and those two settings don't apply.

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

## Checked (2026-11-06, macOS, Claude Code 2.1.318, Codex 0.164.0)

- `claude --bg --worktree <name>` starts in `<repo>/.claude/worktrees/<name>` and `claude agents` lists it with that `cwd`. A trusted repository's worktree is trusted too.
- `claude rm` on a worktree with changes exits 1 and prints, on standard output, `kept <id> — its worktree is still at …` plus either *uncommitted changes* (no flag) or `--discard-unpushed <commit>@<id>`.
- Two Claude Code sessions and one Codex thread started on one repository each changed the same file in their own worktree; the main checkout stayed unchanged.

Windows runs the same rules (`windows/src-tauri/src/sessions/worktree.rs`) with `git.exe` from `PATH` or Git for Windows' usual folders.
