# Start a session later, and queue a prompt for when a turn ends (#512)

Sometimes you know what the next session should do but don't want it to start yet: your limit resets at 14:00, a long refactor should run overnight, or the tests should run after the build agent is done.

On the Mac, Windows and Linux, with the same rules, layout and wording.

## Start a session later

[New session](new-session-steps.md) has **Start now** and **Start at…** on its last step. **Start at…** turns the footer into a time picker:

- **Today** or **Tomorrow**, with the hour and minute. The fields take typed digits, and the arrow keys and the wheel step them like a clock (Shift steps the minutes by 15).
- **When my limit resets**, shown as the reset's time, when Openbar knows it for the agent and account picked. It is read from the same limits the AI section and the Sessions strip show, nothing new is asked of the agent: the latest reset among the windows that ran out, since the work waits for all of them, or with none run out, the five-hour window's next reset. The session starts a minute after it, as Continue after the limit resets (#511) does, so the limit has surely lifted. Claude Code, Codex and Grok CLI report limits (Grok's is its plan's week or month; a limit in money never counts); other agents offer only a time.

**Start at 14:30** saves it. Everything New session would have started with is kept: the folder, agent, account, model, effort, safe commands, whether to share the folder, Background or Terminal, and the first prompt. The project also remembers these choices, as Start does. A background session still needs a first prompt.

At its time, Openbar starts it through the same path Start takes, so it gets the same arguments and safe commands, and [a worktree of its own](session-worktrees.md) if another agent uses the folder at that moment. It shows up in Sessions, in the tray and in [away notifications](away-notifications.md) like any session started by hand.

### The Scheduled list

A **Scheduled** list sits at the top of Sessions, above the running sessions. Each row shows the agent's mark with a small clock, the start of the prompt, the project, the time, and how long is left. Its buttons are **Start now**, **Edit** (the time and the first prompt) and **Cancel**. While anything is scheduled the closed island shows a small clock and how many are waiting, beside the counts or alone when nothing runs, also on the side edge.

A start whose repository has a [setup command](session-worktrees.md#setting-up-a-new-worktree-639) runs it at its time, on the same row, and the agent starts once it succeeds. The row of a failed setup asks **Try again**, **Start anyway** or **Cancel**. New session's Start puts its setup in this list too.

### Missed starts

A start goes by itself up to two minutes past its time. Later than that, Openbar was closed or the computer was asleep or off: the start is marked **Missed at 14:00** and its row asks **Start now** or **Skip** instead of starting by surprise. A start that was going through the start path when Openbar quit is marked missed too, so it is never started twice. A start the agent refused (a folder Claude Code doesn't trust yet, an agent that's gone) stays listed with why, and offers Start now or Cancel.

## Queue a prompt for a running session

While a session works, its reply box gets **Send when done** beside Send, or ⌥↩ on the Mac and Alt+Enter on Windows and Linux. The prompt waits under the box, numbered in the order it goes, and can be edited or removed until then.

It goes in through the normal reply path once the turn really ends: the session finished or is idle, nothing waits on a permission, a question or a dialog, and it isn't stopped by a plan limit. A command the turn left running in the background doesn't hold it back. With several queued, each waits for the turn the one before it began to end; an agent that names no turn start gets the next one after 90 seconds.

A queued prompt whose session ended or was closed, or that the reply path couldn't deliver, moves to **Unsent prompts** in Sessions, with **Copy** and **Remove**. It is never sent later by itself and never dropped. Pictures go only with Send: Send when done takes words.

## Where it's kept

Both lists are saved after every change in `sessions/scheduled-sessions.json` in Openbar's settings folder (`~/Library/Application Support/<Openbar's bundle id>` on the Mac, `%APPDATA%\com.openbar.island` on Windows, `~/.config/com.openbar.island` on Linux), in the same format on all three, written to a side file and renamed over the old one, so a crash mid-write keeps the last list. They survive restarts and updates. At most 50 starts wait and 100 prompts are queued.

## Code

- `windows/src-tauri/src/sessions/scheduled.rs`: the lists, what is due and when, and the file. The service steps it each time it publishes (every one to three seconds) and starts or sends what is due off the lock, through `start_session` (the body of `sessions_start`) and `reply`.
- `windows/src/sessions/Later.tsx`: the picker, the Scheduled list, unsent prompts and the queue under the reply box. `schedule.ts` holds the times and the limit reset, tested in `schedule.test.ts`.
- Mac: `Sources/Openbar/Services/ClaudeSessions/SessionSchedule.swift` holds the same rules as `scheduled.rs`, tested in `Tests/SessionScheduleTests.swift` with the same cases; `ClaudeSessionService` steps it each time it publishes and starts or sends through `startSession` and `send`. `Sources/Openbar/UI/Notch/NotchSessionScheduleViews.swift` has the picker, the list and the queue.
- `windows/scripts/scheduled-cases.mjs` (`bun run test:scheduled`): every island size, the side edge and the enlarged page, in English, German and Russian; the closed island; the spring and reduced motion; the keyboard.
