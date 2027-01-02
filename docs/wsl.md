# Sessions in WSL

Issue #657. Claude Code and Codex sessions running inside WSL distributions show
up in the Windows island next to local ones, with the distribution's name on
them ("Ubuntu"). Permission requests, questions and plans are answered from the
island and the phone, replies reach sessions in tmux and in a plain terminal
tab, and **Open** brings the right tab forward. It works like
[containers](containers.md), with `wsl.exe` in place of `docker exec`. Windows
only.

## Setting it up

1. Settings → Sessions → **WSL**: turn on its switch. It is off by default, and
   the section shows only when Windows has a distribution (WSL 1 or 2). Docker
   Desktop's own ones aren't counted.
2. Press **Add** next to a distribution. Openbar goes into it as its default
   user. When it finds an agent running there as someone else, it offers that
   user as well ("Ubuntu (ada)").
3. Press **Set up** and confirm. This adds Openbar's hooks to
   `~/.claude/settings.json` in the distribution and keeps a copy of the file as
   it was beside it. Nothing else changes there, apart from the `~/.openbar`
   folder the relay uses.
4. **Remove hooks** takes them out. If nothing else in the file changed, the
   copy goes back byte for byte, with the file's mode.

Sessions are listed without Set up too; their permission requests need it. Once
a distribution is added, connecting makes the `~/.openbar` folder in it, with
the relay's own files. Your settings there stay as they are until Set up.

## How it works

`wsl.exe -d <distribution> [-u <user>] --exec sh -c '<loader>'` runs the same
[`Resources/remote-agent.sh`](../Resources/remote-agent.sh) as an SSH host and a
container do, in the modes `probe … wsl`, `agent wsl`, `relay` and `codex`. No
port is opened and no interop is needed inside: everything goes through the
standard input and output of `wsl.exe`. The hooks carry their own marker, `#
openbar-wsl-hook <app>`.

In the `wsl` modes the script says a little more at each look: the terminal each
session is in and whether an editor's server owns it, whether an agent runs in a
terminal at all, which other users run one, and the Claude Code homes named by a
running `claude`'s `CLAUDE_CONFIG_DIR`.

### A distribution is left to sleep

Windows stops a distribution about 15 seconds after the last thing in it ends,
and any `wsl.exe` of ours would keep it awake or start it. So:

- The link goes in only when `wsl.exe --list --running` names the distribution.
  Asking neither starts one nor keeps it awake.
- It stays while a Claude Code session is listed there, while `claude` or
  `codex` runs in a terminal, or while someone else's `wsl.exe` (an open tab, an
  editor) holds the distribution awake anyway. Three minutes after the last of
  them it lets go, and Settings says the distribution is running with no session
  in it.
- It looks again when a new `wsl.exe` appears (checked every second), and
  otherwise asks for the running ones every 20 seconds. Where the `wsl.exe` of
  an elevated terminal goes can't be read, so while one is open it looks into a
  running distribution every three minutes.
- Only **Set up** and **Remove hooks** may start a stopped one. The confirmation
  says so.

`wsl --shutdown` and `--terminate` end the link. Its sessions leave, waiting
requests are let go, and the status is "Not running", not an error. A link that
breaks while the distribution still runs is made again.

### Finding the tab

`wsl.exe`'s process says nothing about which `/dev/pts/N` it shows. Openbar
writes a unique title to the session's terminal from the Linux side (an OSC 0
sequence), reads the titles of the consoles whose `wsl.exe` is in that
distribution, and the one that bears the mark is the tab. The old title is put
back; when no console shows the terminal, its title is left empty. For a session
in tmux the mark goes to the client used last. The tab found is remembered while
the session and that `wsl.exe` live.

From there on a tab is like any other on Windows
([terminal-hosts.md](terminal-hosts.md)): replies are typed into its console as
a bracketed paste, then Return, once the session is checked to be free.

### Folders both sides see

`/mnt/c/code/app` and `C:\code\app` are one project: grouping, quiet folders and
approval rules treat them as one. The mount points come from
`/proc/self/mountinfo`, so a root moved in `wsl.conf` works. Pictures in a reply
go the other way, as `/mnt/c/…` paths; where the drives aren't mounted the reply
is refused.

## What doesn't work yet

- Replies into the terminals of VS Code, VSCodium, Cursor, Windsurf and
  Antigravity windows on WSL. The reply field says so; approvals work, and Open
  brings the window forward.
- **New session** in a WSL folder.
- Hooks go into `~/.claude/settings.json` only. Sessions under another
  `CLAUDE_CONFIG_DIR` are listed, but their requests are asked in the terminal.
- Replies and Open for a tab of an elevated terminal: Windows lets no ordinary
  program reach it.
- zellij and screen inside WSL: Open and replies don't find them.
- What the app leaves out for any session on another host: Stop and Compact,
  Commit and Open PR, the pictures an agent made, and the Running list.
