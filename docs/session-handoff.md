# Handoff when a turn ends

When a session's turn ends, its page shows a **Handoff** line above **Last reply** (#404): which files the turn changed, which tests, builds or lints it ran and how they went, and what is still open. A turn that leaves something open reads **Done · 2 open** instead of a plain **Done**, so you can tell finished work from code that still needs deploying or checking. It works the same on the Mac, Windows and Linux.

## What it shows

The line is a row of chips, styled like the Recent tools:

- The files chip gives how many files the turn changed and the lines added and removed. With Show previews on, clicking it opens **Changes in this turn**, the turn's edits file by file.
- Each check the turn ran gets a chip with ✓ when it passed, ✗ when it failed and ? when the agent doesn't say. Hovering over a chip shows the command. A turn that ran no check says **Nothing checked**.
- **N open** is an amber chip that folds out the list of open items.

Open items come from three places:

1. Tasks in the session's task list that aren't done.
2. Checks whose last run failed. Running the same command again later in the turn replaces the earlier result.
3. With Show previews on, the last reply: a list under a heading like "Next steps", "Still to do", "TODO" or "Remaining" (in every language Openbar ships, plus Polish), unchecked `- [ ]` items, and sentences like "You still need to deploy it".

The count also shows after **Done** in the session's row and on its page, after **Done after 4m** in the notice when the turn ends, as an amber ring with the total on the closed island, and on the session's tile in **While you were away**. With the island on a side edge, a finished session's dot turns amber instead of green. A turn that ended on an error keeps its error state.

Above the chips the page says in [one sentence](session-sentence.md) what the turn did and what it asks.

The enlarged page shows the turn's handoff above its answer, and the whole session's files and checks in the sidebar.

A session that never edits a file, runs a check or leaves anything open shows no handoff.

## Finishing the work

A strip under the chips takes the finished work from uncommitted files to a merged pull request (#618), on the Mac, Windows and Linux. It has four steps, **Commit**, **PR**, **Checks** and **Clean up** (no Clean up outside a worktree), and shows one next step at a time. The step is read from the repository each time, so a restart in the middle changes nothing.

- **See changes** shows every uncommitted change in the checkout, by the same rules as `/diff` from the phone.
- **Commit** opens a message filled in from the session's name. The files the session changed are ticked; the others are listed and left out. New files that are hidden or named like a secret are never offered. Your own git identity, signing and hooks apply, and nothing is added to the message.
- On the default branch or a detached `HEAD`, a new branch comes first. In the folder itself, new sessions then [get a worktree](session-worktrees.md#when-a-folder-is-in-use) until you switch back to the default branch, so they don't add to this one.
- **Commit and open PR** also pushes the branch and opens a draft through your own `gh`. A pull request the branch already has is picked up. Without `gh`, or on another host, the branch is pushed, the host's own page opens when it has one, and the strip says it can't follow the checks.
- When a hook refuses the commit, its last line shows and **Send to** the agent hands it the output.
- **Checks** shows each check of the pull request as it runs. GitHub is asked when the strip opens (and once more half a minute later) and while a check runs and the strip is on screen, at most every 30 seconds, and less often when it asks for a pause.
- When a check fails, **Show log** opens the end of its log, and **Let Claude fix it** (or the session's own agent) sends the check's name and that log as an ordinary reply. You read the text before it goes. The button is missing for a session that can't take a reply, and the log for a check GitHub Actions didn't run.
- You merge on GitHub. Once the pull request is merged with the worktree's last commit in it, squashed and rebased ones included, **Clean up** removes the worktree and its local branch. Changes nobody committed are asked about first. **Keep** leaves the worktree and doesn't ask about that branch again. Only worktrees Openbar or Claude Code made are ever removed.

The same steps come to a linked phone, as messages with buttons in the session's thread: see [Notifications away from the computer](away-notifications.md#finishing-the-work).

Nothing is committed, pushed or sent without a click. Openbar never force pushes, merges, skips hooks, changes git settings or pushes to the default branch. It keeps one note in the repository's own git config, `branch.<name>.openbarAgent`, for a branch it made in the folder itself: whose work is on it. Git deletes the note with the branch. The strip is hidden for sessions on remote hosts and in containers.

## What counts as a check

A shell command counts when it runs a test, build, lint, type check or format check, for example `npm test`, `bun run typecheck`, `pnpm lint`, `tsc`, `vitest`, `swift test`, `./build.sh`, `xcodebuild`, `cargo test`/`build`/`clippy`/`check`, `pytest`, `go test`/`vet`, `make`, `gradle`, `mvn`, `dotnet test`, `rspec`, `mix test` or `deno test`. A leading `cd`, environment variables, `npx`, `bunx`, `uv run`, `poetry run`, `bundle exec` or `timeout` is skipped, and in `a && b | c` the first part that is a check decides. Installs, dev servers and formatters that rewrite files (`prettier --write`, `cargo fmt`) don't count.

A zero exit code can belong to a later command. For `npm test | tail`, `npm test || true` and `npm test; echo done`, Checked shows the test with an unknown result. A reported failure still shows as failed. In `npm test && echo done` a successful exit also means the test passed.

Openbar looks inside `docker exec`, `docker compose exec` and `docker compose run` for the command after the container or service name. Detached invocations, help, test discovery and compile-only test commands are skipped. Explicit watch modes such as `jest --watch` are excluded too. Bare `vitest` still counts because it can run once in CI.

The cases live in `Tests/Fixtures/handoff-commands.json` and `Tests/Fixtures/handoff-replies.json`. The Mac tests and the Windows/Linux tests both read them, so both sides decide the same way.

## Pass or fail, per agent

| Agent | Command | Result |
|---|---|---|
| Claude Code | the Bash call | failed when the call ends with an error (`PostToolUseFailure`, `is_error`); Claude Code gives no exit code. A command sent to the background shows **?** |
| Codex | `commandExecution` | `exitCode` and status; the exit code is kept |
| Gemini CLI, Devin and other hook agents | their shell tool, mapped to Bash | the agent's own failure flag |
| Aider | the commands it runs | **?**, since Aider doesn't report a result |

## Privacy

For the chips, nothing is sent anywhere and no AI service is asked. Openbar works it out on your computer from what the Sessions page already reads.

- With Show previews off, a shell command is matched in memory and only the kind of check and its result are kept, never the command. The files chip shows a count, and open items say only what kind they are ("Tests failed", "A task not done yet"). The last reply isn't read.
- With Show previews on, the turn's file paths, the commands' first lines, the open items' words and the turn's changes (at most 30) are kept in memory too. Turning previews off clears them.

[PRIVACY.md](PRIVACY.md) has the rest.

Code: `Services/ClaudeSessions/SessionHandoff.swift` and `UI/Notch/NotchSessionHandoffView.swift` on the Mac; `windows/src-tauri/src/sessions/handoff.rs`, `windows/src/sessions/Handoff.tsx` and `handoff.css` on Windows and Linux. The strip is `Services/ClaudeSessions/SessionFinish.swift` and `UI/Notch/NotchSessionFinishStrip.swift` on the Mac, and `windows/src-tauri/src/sessions/finish.rs`, `windows/src/sessions/FinishStrip.tsx` and `finish.css` on Windows and Linux.
