# Mute or hide sessions, and quiet hours

Some sessions don't need you: a long refactor you'll read tomorrow, a folder of experiments, a teammate's session on a shared host. **Mute** and **Hide** quiet one session or a whole folder, and **Quiet hours** quiet everything on a schedule.

## Mute and hide

On Windows and Linux, the **⋯** that takes the place of a row's clock under the pointer, or a right-click on the row. On the Mac, a right-click (or Control-click) on the row. On every system, the **⋯** beside rename at the top of a session's page.

| | Muted | Hidden |
|---|---|---|
| In the list | yes, with a small bell mark, and it still says "waiting" | no, the list ends with "3 hidden" and a **Show** button |
| Sounds, island opening, reminders | none | none |
| Waiting count of the closed island, the tray | not counted | not counted |
| A permission ask | stays in the list and can be answered there | goes straight back to the agent, so its terminal asks as usual; one the island already held when you hid it is let go too |

The menu has **Mute / Unmute**, **Hide / Show again**, **Mute this folder** and **Hide this folder**.

- A session's own mute or hide lasts as long as the app runs and follows the session id, so a resumed session stays as it was.
- A folder rule is kept in the settings file and survives a restart.

## Folders

A rule on a folder covers the project, not only that exact path:

- its subfolders;
- its git worktrees: `.claude/worktrees`, `.openbar/worktrees` and `.gemini/worktrees` count as their repository, the same rule the grouping uses (see [session worktrees](session-worktrees.md));
- symlinks, on this computer: a rule on a link and a session in the real folder are the same folder.

A sibling (`/work/app-two` for a rule on `/work/app`) is not covered.

A session on another machine is matched by its host **and** its path, so muting `~/work` on one server does not mute it on this computer or on another server. Remote paths are compared as written, so give the full path (`/home/me/work`). A session in WSL on a Windows drive follows the rules for the Windows folder too.

**Settings › Sessions › Muted and hidden folders** lists the rules, switches each between mute and hide, removes them, and adds a folder by path (on the Mac, **Add Folder…** picks one in Finder). Where both a mute and a hide cover a session, hide wins.

### What Hide cannot do

Hide hands a permission ask back to the agent's own prompt, which only works for agents the island hears through hooks (Claude Code and the agents that report through hooks). Codex's server, the agents that take their answers only from the island and sessions an editor's own panel runs hold the request, so for them **Hide behaves as Mute**: they stay in the list with their ask, and nothing can sit on a held permission out of sight.

## Quiet hours

**Settings › Sessions › Quiet hours**: a start, an end and the days. The end may be earlier than the start (22:00 to 08:00 crosses midnight). A day is the day the period **starts**, so a Friday 22:00 to 08:00 runs into Saturday morning.

During quiet hours:

- no sounds, and the island does not open by itself;
- sessions still update in the list;
- reminders wait, and come when the hours end.

Two options:

- **Let permission asks through** (on by default): an agent blocked on you still plays its sound and opens the island. Finished turns, errors and questions stay quiet.
- **Also when Focus or Do Not Disturb is on**: uses the detection reminders already use, and counts the same as the schedule. Where the system doesn't tell (some Linux desktops, or a Mac without Accessibility for Openbar), only the schedule counts.

The schedule follows the wall clock, so the night the clocks change is as long as the clock says.

## Notices and questions from scripts

What `openbar notify`, `openbar ask` and `openbar mcp` send with a project folder follows that folder's rule: a muted folder's rows show with the bell mark and stay quiet, a hidden folder's notices are dropped and its questions are answered `hidden` at once. Quiet hours keep them quiet too, a question counting as a question, not as a permission ask. See [island-protocol.md](island-protocol.md#in-the-island).

## What is not covered yet

- Phone messages (#214) are not in this build; when they arrive they must skip muted and hidden sessions.
