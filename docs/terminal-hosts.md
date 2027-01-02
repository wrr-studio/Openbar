# Where Open and Reply reach a session

Issue #121. A session shows up in the island whatever terminal it runs in,
because Claude Code's registry and hooks don't care about the terminal. Open
and Reply have to reach the session's own tab, pane or window, so each
terminal is found and talked to its own way. This page lists them and how
each was checked.

## Mac

The host is read from the session's own environment, innermost terminal
first:

1. `HERDR_ENV`, `HERDR_PANE_ID`, `HERDR_SOCKET_PATH` and `HERDR_SESSION`
   (Herdr, #328). They count only when a Herdr server (`herdr server`) is an
   ancestor of the session with no zellij or tmux server between: Herdr
   starts each pane's program itself, while a tmux or zellij started in a
   pane runs its own server, whose sessions are that one's. Herdr sets
   `TERM_PROGRAM=herdr` over the outer terminal's.
2. `ZELLIJ`, `ZELLIJ_SESSION_NAME` and `ZELLIJ_PANE_ID` (zellij, #235). They
   count only when a zellij server is an ancestor of the session: zellij
   starts each pane's program itself, while an editor, or a tmux, started
   from a pane runs apart from it. zellij leaves the outer terminal's
   `TERM_PROGRAM` alone, so its variables are read first.
3. `TMUX` and `TMUX_PANE` (tmux). The pane's device is checked against the
   session's before it counts, since an editor opened from tmux keeps those
   variables too.
4. `CMUX_SURFACE_ID`, `CMUX_WORKSPACE_ID`, `CMUX_SOCKET_PATH` and
   `CMUX_BUNDLE_ID` (cmux, #327). They count only when cmux is the nearest
   app above the session, with no tmux, zellij or Herdr server between: a
   multiplexer started in a cmux pane, and an editor or another terminal
   opened from one, keep the variables too. cmux sets
   `TERM_PROGRAM=ghostty`, the engine it is built on, so its variables are
   read before `TERM_PROGRAM`.
5. `ORCA_STRUCTURED_SESSION=1` with `ORCA_AGENT_SESSION_ID` and
   `ORCA_USER_DATA_PATH` (an agent chat or a bot's session of Orca, #630).
   Going up from the session there must be Orca, and before it no other app
   in the Dock, no tmux, zellij or Herdr server and no other agent: a
   `claude` the chat's agent runs in a shell, or leaves in the background,
   keeps the variables and isn't the chat. On Linux Orca's launcher takes in
   what an agent leaves behind, so the program right under it must have
   started with it.
   Then `TERM_PROGRAM=Orca` with `ORCA_TERMINAL_HANDLE` and
   `ORCA_USER_DATA_PATH` (an Orca terminal, #570); without a `TERM_PROGRAM`,
   which Orca takes out of an Agent Teams pane, the handle and the data
   folder are enough (#630). They count only when nothing but Orca holds the session:
   going up from it, no app in the Dock but Orca, no tmux, zellij or Herdr
   server, and the session on the device of the topmost process that has
   one ([below](#orca-570)). A terminal started from an Orca tab sets its own
   `TERM_PROGRAM`.
6. `TERM`. kitty (`xterm-kitty`), Ghostty (`xterm-ghostty`) and Alacritty
   (`alacritty`) set it, and kitty and Alacritty leave a `TERM_PROGRAM` they
   inherited alone. Alacritty on the Mac seldom has its own `TERM` (its
   terminfo isn't installed with the app), so `ALACRITTY_WINDOW_ID` counts
   too, once the nearest app above the session is Alacritty: one started
   from an editor's or another terminal's shell inherits that one's
   `TERM_PROGRAM`, bundle identifier and pane variables (#326).
7. `TERMINAL_EMULATOR=JetBrains-JediTerm`, set by a JetBrains IDE's
   terminal (#329), when no terminal named itself in `TERM_PROGRAM`. The IDE
   is the app macOS holds responsible for the process, as for `vscode`
   below, so an editor or terminal started from an IDE's terminal is told
   apart from it.
8. `TERM_PROGRAM`, set by the terminal itself: `Apple_Terminal`,
   `iTerm.app`, `ghostty`, `WezTerm`, `WarpTerminal`, `vscode`. For `vscode`
   the editor comes from the app macOS holds responsible for the process,
   since an editor started from another one's terminal inherits that one's
   bundle identifier. For `WarpTerminal` the pane is the one
   `WARP_FOCUS_URL` names, once the nearest app above the session is Warp
   (an editor or IDE started from a Warp tab keeps the tab's variables).
9. `__CFBundleIdentifier`, which the app that started the shell put there. A
   JetBrains IDE's identifier counts too (any app with a
   `Contents/Resources/product-info.json`).

| Host | Open | Reply | How it is reached | Needs |
|---|---|---|---|---|
| Terminal | tab | yes | AppleScript, tab by device | Automation |
| iTerm2 | window, tab, split | yes | AppleScript, session by `tty` | Automation |
| Ghostty 1.4+ | window, tab, split | yes | AppleScript, terminal by `tty` (`input text`, `send key "enter"`) | Automation |
| Orca | window, worktree, tab and pane | yes | Orca's own API on the socket its `orca-runtime.json` names, with the token there: `terminal.send` (a bracketed paste, then Return), `terminal.focus` ([below](#orca-570)) | nothing |
| Orca's agent chats and bots | window, worktree and the chat's tab | yes | the same API: `agentSession.send`, `agentSession.reveal` ([below](#agent-chats-and-bots-630)) | nothing |
| tmux on a remote host over SSH ([remote hosts](remote-hosts.md)) | pane and window in the host's tmux | yes | the host's `tmux` through the island's `ssh` link: `paste-buffer -p`, `send-keys Enter` | the host set up in Settings |
| A terminal tab on WSL ([WSL](wsl.md)) | window and tab | yes | the console whose title takes a mark put on the session's Linux terminal for a moment, then as any tab on Windows; in tmux there, through the distribution's `tmux` | the distribution added in Settings |
| tmux, in any of these | pane, window, and the terminal attached to it | yes | `tmux -S <socket>` of the pane's own server: `paste-buffer -p`, `send-keys Enter`, `select-window`, `select-pane`, `switch-client` | nothing |
| zellij 0.44+, in any of these | tab and pane, and the terminal attached to it | yes | `zellij --session <name> action` with the server's own binary: `paste --pane-id`, `send-keys --pane-id … Enter`, `go-to-tab-by-id`, `focus-pane-id` | nothing |
| Herdr 0.9+, in any of these | workspace, tab and pane, and the terminal attached to it | yes | Herdr's socket API on the pane's `HERDR_SOCKET_PATH`: `pane.send_input` (a paste, bracketed when the pane asks for it), `pane.send_keys`, `pane.focus` | nothing |
| cmux | window, workspace, pane and the tab in it | yes | cmux's socket on the session's `CMUX_SOCKET_PATH` (`surface.focus`, `terminal.paste`, `surface.send_key`), else cmux's AppleScript by the surface id (`focus terminal`, `input text`, `perform action "text:…"`) ([below](#cmux-327)) | Automation, or Automation mode in cmux's Settings |
| WezTerm | tab and pane, then the window | yes | `wezterm cli` with the pane's socket: `send-text`, `activate-tab`, `activate-pane`, pane checked by `tty_name` | nothing (Accessibility to raise one window of several) |
| kitty, remote control on | window | yes | `kitten @ --to $KITTY_LISTEN_ON`, window checked to list the session's pid | `allow_remote_control` and `listen_on` in kitty.conf |
| kitty, remote control off | app | no, says so | | |
| VS Code, Insiders, Cursor, Windsurf, VSCodium, Antigravity | window holding the folder, then the terminal | yes | the bridge extension (`Tools/AntigravityBridge`), installed per editor from Settings | the extension |
| JetBrains IDEs (IntelliJ IDEA, PyCharm, WebStorm, GoLand, PhpStorm, RubyMine, CLion, Rider, RustRover, Android Studio …), with the bridge plugin | project window, then the terminal tab | yes | the bridge plugin (`Tools/JetBrainsBridge`) in the IDE, on `~/.openbar/terminals/<IDE pid>.sock` | the plugin, installed per IDE from Settings, and a restart of the IDE |
| JetBrains IDEs without the plugin | project window | no: "Install the JetBrains bridge to reply", with a way to Settings | the project Claude Code's JetBrains plugin lists as open in that IDE, opened again through the IDE's launcher (`<IDE>.app/Contents/MacOS/<launcher> <folder>`), which brings its window forward (`open -a` doesn't); else the window whose title names the session's folder (Accessibility) | nothing |
| Alacritty (Mac) | window | yes | the window bearing a mark the island puts in its title for a moment through the session's terminal device, raised through Accessibility, then a paste (⌘V sent to Alacritty's process) and Return ([below](#alacritty-326)) | Accessibility |
| Alacritty on Linux (X11) | window | yes | the window `ALACRITTY_WINDOW_ID` names, raised by `_NET_ACTIVE_WINDOW`, then a paste (Ctrl+Shift+V through XTEST) and Return ([below](#alacritty-326)) | nothing |
| Warp | window, tab and pane | yes | the pane's focus link (`WARP_FOCUS_URL`, `warp://session/<id>`) opened in the Warp the session runs in, then the window bearing a mark the island puts in its title for a moment through the session's terminal device (Accessibility), then a paste (⌘V sent to Warp's process) and Return ([below](#warp-325)) | Accessibility |
| Warp from before May 2026 (no focus link) | app | no: "Replies reach Warp when the session runs inside tmux or zellij" | | |
| Warp on Linux (X11) | window, tab and pane | yes | the focus link given to Warp's own program, then the window bearing the mark, then a paste (Ctrl+Shift+V through XTEST) and Return ([below](#warp-325)) | nothing |
| GNOME Terminal, Konsole and Ghostty 1.4+ on Linux (X11) | window and tab | yes | the terminal is asked over D-Bus to select the session's tab, then the window showing it is found (by a mark in its title for a moment; Konsole says it itself), then a paste (Ctrl+Shift+V through XTEST) and Return ([below](#gnome-terminal-konsole-xfce-terminal-and-ghostty-on-linux-540)) | nothing |
| Xfce Terminal, and Ghostty before 1.4, on Linux (X11) | window, and the tab when it is the selected one | yes, while the session's tab is the selected one of its window | the same way, without selecting the tab ([below](#gnome-terminal-konsole-xfce-terminal-and-ghostty-on-linux-540)) | nothing |
| A window Openbar opened itself on Linux (a new session, one brought back), in any terminal but kitty with remote control and WezTerm | window, and the tab where the terminal can be asked for it | yes, also behind other windows and a locked screen | a small program of Openbar's between the terminal and the agent, on a socket of its own ([below](#windows-openbar-opens-on-linux)) | nothing |
| anything else | app | no, says so ("Replies aren't available in … yet") | | |

The reply is always one bracketed paste per image path and one for the text,
then Return, as `ClaudeTyping.steps` lays out, so line breaks stay text.

tmux, zellij and Herdr can be nested in one another, and any of them can run
in a cmux pane. Open goes from the innermost pane outward: the multiplexer selects the pane, then the terminal
its client runs in is brought forward the way a session in it would be, a
pane of the outer multiplexer included.

### No terminal attached (#235)

When the session's tmux, zellij or Herdr, or a multiplexer around it, has no
client at all, Open says so on its button ("Detached · Attach") for ten
seconds. Pressing it runs `zellij attach <name>`, `tmux -S <socket>
attach-session -t <session>`, or `herdr session attach <name>` (plain `herdr`
for Herdr's default session) in a new window of the terminal the person's
sessions use (a new workspace when that is cmux). On
Windows and Linux the service works that line out again when Attach is
pressed; the page never sends one. Replies still reach a detached pane.

### zellij, how it is reached

- Every `zellij action` from outside a session goes to the client that was
  used last (typed into last), like tmux's most active client.
  `focus-pane-id` only works once a client has had input since it attached;
  until then Open still changes the tab. It exits with 2 when the pane is
  already focused, which counts as done.
- The pane's tab (`tab_id` from `list-panes --json`) is selected first with
  `go-to-tab-by-id`, which works on a client that hasn't been used yet.
- `list-clients` names each client's focused pane and nothing else: no
  process, no device. The client's process is found by its unix socket: on
  the Mac `lsof -U` gives the peer address of each `zellij` process's
  socket, on Linux `ss -xn` the peer inode, and a client is the process whose
  socket's peer is one of the server's. Among several, the one whose device
  was read last (its access time, which input updates) is the one used last.
  Windows has no way to see a socket's peer from outside, so a client counts
  there when its command line names the session (`attach <name>`, `-s
  <name>`) or when it started the server (a plain `zellij`).
- zellij names each server's socket with a hash
  (`$TMPDIR/zellij-<uid>/contract_version_1/<hash>`), not the session, so the
  session comes from the pane's environment. Renaming a session leaves the old
  name there; Open and Reply then find nothing.
- Client and server have to be the same version, so the server's own binary
  (`proc_pidpath`, `/proc/<pid>/exe`, the process image) runs every action.

### Herdr, how it is reached (#328)

Herdr ([herdrdev/herdr](https://github.com/herdrdev/herdr), herdr.dev,
0.9.5 when this was written) is a multiplexer made for coding agents. Its own
CLI and agents talk to its server over a socket API, one JSON request per
line (`{"id":…,"method":"pane.focus","params":{"pane_id":"w1:p2"}}`) and one
answer per line; Openbar speaks it directly, so no `herdr` binary has to be
found for Open or Reply.

- Every pane's environment holds `HERDR_ENV=1`, the pane (`HERDR_PANE_ID`,
  `w1:p2`), its workspace and tab, the server's API socket
  (`HERDR_SOCKET_PATH`, `~/.config/herdr/sessions/<name>/herdr.sock`, or
  `~/.config/herdr/herdr.sock` for the default session) and, for a named
  session, `HERDR_SESSION`. Openbar talks only to a socket of the person's
  own (checked with `lstat`), never to a path the environment points at
  otherwise.
- Pane ids are never given again once a pane closes, and a moved pane's old
  id still finds it.
- **Reply:** `pane.send_input` with the text, which Herdr wraps in bracketed
  paste when the pane asked for it, then `pane.send_keys` `enter`. Neither
  moves the focus.
- **Open:** `pane.get` checks the pane is there, `pane.focus` switches to its
  workspace and tab and focuses it. Herdr keeps one focus for the whole
  session, which every attached terminal shows. The terminal that comes
  forward is the one of the client used last, found as for zellij: the
  client is a `herdr` process on a terminal whose unix socket's peer is one
  of the server's sockets other than the API socket (a `herdr pane …` run
  from some terminal talks over that one and is no client), `lsof -U` on the
  Mac, `ss -xn` and `/proc/<pid>/fd` on Linux.
- **Which pane is in front (#210):** `session.snapshot`'s
  `focused_pane_id` is the pane and a terminal is attached, then that
  terminal is asked as below.
- The server starts as a child of the first client and stays when the client
  goes (`herdr server`, or `herdr server --handoff-import …` after an update).
- **Herdr's own agent states** (idle, working, blocked, done) come from its
  screen-reading detection or its own hooks. Openbar doesn't read them: the
  island already has each session's state from the agent's own hooks and
  records, which say more (the tool, the question, the plan).
- **Windows.** Herdr runs natively there too (x64, in beta; it runs on
  ARM64 Windows under emulation). `HERDR_SOCKET_PATH` is then a small file,
  `%APPDATA%\herdr\sessions\<name>\herdr.sock`, holding the server's pid
  and a stamp (`9632:1795872492618554900`), and the API is a named pipe
  named after that path (`\\.\pipe\C:\Users\…\herdr.sock`). Openbar
  opens the pipe only when the file names the session's own server and
  Windows says that process serves the pipe (`GetNamedPipeServerProcessId`),
  since any process could open a pipe of that name first. A pipe's other end
  can't be seen from outside, so a `herdr.exe` counts as the session's
  client when it started the server or when its command line attaches that
  session (`herdr --session <name>`, `herdr session attach <name>`, a plain
  `herdr` for the default one); the console or Windows Terminal it runs in
  comes forward as for zellij.

## Windows

| Host | Open | Reply | How |
|---|---|---|---|
| Windows Terminal, classic console | tab, window | yes | console attach (`hosts/console.rs`); the window is the one that owns the console's hidden window, and when that window has several tabs, Open names the console with a mark for a moment and selects, through UI Automation, the one tab bearing it (a tab is named after its console's title, which several can share); a tab renamed by hand, or a pane beside others in its tab, isn't found, and only the window comes forward |
| VS Code, Cursor, Antigravity, Windsurf | terminal | yes | IDE bridge (`hosts/bridge.rs`); the programs each goes by are [below](#editors-that-changed-their-names) |
| JetBrains IDEs, with the bridge plugin | project window, then the terminal tab | yes | the plugin, registered in `%LOCALAPPDATA%\Openbar\terminals\<IDE pid>.json` with a loopback port and a key (`hosts/jetbrains.rs`, `hosts/bridge.rs`) |
| JetBrains IDEs without it | project window | no, says so | the project Claude Code's lock file lists, given to the IDE's launcher (`bin\idea64.exe <folder>`), else the IDE's window whose title names the folder |
| zellij 0.44+ (native; zellij runs on Windows since 0.44) | tab and pane, then the console its client runs in | yes | `zellij.exe --session <name> action`, as on the Mac (`hosts/zellij.rs`) |
| Herdr 0.9+ (native) | workspace, tab and pane, then the console or Windows Terminal its client runs in | yes | Herdr's socket API over its named pipe, as on Linux (`hosts/herdr.rs`) |
| Orca | window, worktree, tab and pane | yes | Orca's own API over the named pipe its `orca-runtime.json` names, served by Orca's own process (`hosts/orca.rs`); the session's console is ConPTY's, so agents that read a console's keys (Codex, Goose and the others typed into plainly in Windows Terminal) get plain keys there too ([below](#orca-570)) |
| Orca's agent chats and bots | window, worktree and the chat's tab | yes | the same API: `agentSession.send`, `agentSession.reveal` ([below](#agent-chats-and-bots-630)) |
| WezTerm | tab and pane, then the window | yes | `wezterm.exe` beside the session's `wezterm-gui.exe`, by `WEZTERM_PANE` and `WEZTERM_UNIX_SOCKET`; only those two variables are read from the session's environment block (`process::environment_values`) |
| Alacritty | window | yes | the session's console through Alacritty's ConPTY, as for Windows Terminal; the window by the console's title ([below](#alacritty-326)) |
| Warp | window, tab and pane | yes | the session's console through Warp's ConPTY, as for Windows Terminal; Open gives the pane's focus link to `warp.exe` (without one, a Warp from before May 2026, it only raises the window), then raises the window bearing the console's title, marked for a moment ([below](#warp-325)) |
| Git Bash (mintty), Tabby, Hyper, ConEmu, Rio | window | no, says so | named from the process tree |

## Editors that changed their names

On Windows and Linux an editor is told by its program's name, and the bridge
extension goes in through its command, so a rename breaks both. The names, read
from the packages of December 2026:

| Editor | Linux program and command | Windows program | Extensions |
|---|---|---|---|
| Antigravity IDE 2.x | `antigravity-ide` | `Antigravity IDE.exe` | `~/.antigravity-ide` |
| Antigravity 1.x, the editor | `antigravity` | `Antigravity.exe` | `~/.antigravity` |
| Devin 3.x, which Windsurf became | `devin-desktop` (its .deb keeps `windsurf` as a link) | `Devin.exe` | `~/.devin` |
| Windsurf 2.x | `windsurf` | `Windsurf.exe` | `~/.windsurf` |

On Linux `antigravity` (`antigravity-app` since 2.42) is now Google's agent app
too, which has no terminal and takes no extension. An editor has VS Code's
`resources/app/product.json` beside its program; the agent app is packed in a
`resources/app.asar` (`linux/hosts.rs`, `linux/ide.rs`).

On Windows `Devin.exe` is left out of the editors on purpose. A session in it is
reached through its console, and Open brings the window forward, both with no
extension; as an editor it would need one. (`devin.exe` is also the Devin CLI.)
The Mac goes by bundle identifiers, and Devin kept Windsurf's
(`com.exafunction.windsurf`).

Devin offers to copy Windsurf's settings and extensions the first time it opens,
and never does if its folders are already there, which its command line makes. So
on Linux the installer leaves Devin alone while `~/.windsurf` exists and
`~/.devin/extensions` doesn't, or is still being copied (`awaits_first_start`).
With an old and a new editor side by side, the extension goes into the new one,
and Remove takes it out of both.

An editor run by a system-wide Electron, as Arch's `code` and the AUR's
`devin-desktop` are, has `electron` for a program and isn't recognized.

## Which tab is in front (#210)

The sound when a session waits stays quiet when the session's own tab or pane is in front and on screen. Each host is asked as below; anything else, a slow answer (over 1.5 s) or an error plays the sound. The notice about a request that comes while another app is in front (#594) goes by the same answer.

| Host | How it tells |
|---|---|
| Terminal, iTerm2, Ghostty 1.4+ (Mac) | the app is frontmost with its window the front ordinary window on screen, then AppleScript gives the device of the front window's selected tab (`selected tab`, `current session`, `focused terminal of selected tab`); never asks for Automation |
| WezTerm | `wezterm cli list-clients`: the focused pane of the client used last, with WezTerm's window in front |
| kitty, remote control on | `kitten @ ls`: `is_focused` on the OS window, the tab and the window |
| tmux | `#{pane_active}#{window_active}` is `11`, then the terminal of the client used last on that session is asked the same (Linux: kitty, WezTerm, or a tmux or zellij around it) |
| zellij | every attached client has the pane focused (`list-clients`), then the terminal of the client used last is asked the same; none has it: hidden; only some: can't tell |
| Herdr | Herdr's one focus (`session.snapshot`) is the pane, then the terminal of the client used last is asked the same; no terminal attached: hidden |
| cmux | cmux is in front, and the surface is the focused one of cmux's key window (`system.identify` and `window.list`, or AppleScript's `focused terminal of selected tab of front window`); with no socket access and no Automation permission yet: can't tell |
| Orca | a window of Orca's is in front, Orca's focused window shows the terminal's worktree (`window.list`), and the terminal is the selected pane of the selected tab there (`terminal.list` with its layout); for an agent chat, its tab is a selected one there (`session.tabs.list`) |
| Classic console (Windows) | its window is the foreground window and not minimised |
| Windows Terminal | its window is in front, and the selected tab (UI Automation) bears the console's title (`GetConsoleTitleW`) and no other tab does |
| JetBrains IDEs, with the bridge plugin | the IDE is in front, and the plugin says the session's project window is the active one, its terminal tool window is open and the session's tab is the one selected there |
| Alacritty (Mac) | Alacritty is in front and the session's window is its focused one |
| Alacritty (Windows) | the session's window is the foreground window and not minimised |
| Alacritty (Linux, X11) | its window is the one the window manager calls active |
| A window Openbar opened on Linux | the terminal around it is asked as for any session in it |
| Warp (Mac, Linux on X11) | Warp is in front and its focused (active) window bears the session's title mark, written for a moment through the session's terminal device |
| Warp (Windows) | Warp's window in front bears the session's console title, marked for a moment, and no other Warp window does; a look while Open marks the title can't tell |
| Editors, JetBrains IDEs without the plugin, Warp on the Mac or Linux without a focus link or on Wayland, GNOME Terminal, Konsole, Xfce Terminal, Ghostty on Linux, remote and background sessions | can't tell: the sound plays |

## Alacritty (#326)

One Alacritty process owns every window, and a window is one shell, so finding
the right window is the whole job. Alacritty puts `ALACRITTY_WINDOW_ID` in the
shell's environment on the Mac and Linux (not on Windows), but only on X11 is
it something another program can look up. `alacritty msg` only creates
windows and changes the config; nothing in Alacritty types into one. On every
system replies and keys reach the session, and Open raises its own window.

### Mac

`ALACRITTY_WINDOW_ID` is the address of the window object inside Alacritty
(winit's `WindowId` on macOS), so the window is found by its title instead:

- **Found** when the nearest app above the session is Alacritty and the
  session has a terminal device. The island writes to that device, which is
  what the terminal shows and not what the session reads: it saves the title
  on Alacritty's title stack (`CSI 22 t`), names the window with a mark
  (`OSC 2`), looks for the one window bearing the mark (Accessibility), and
  gives the title back (`CSI 23 t`). No window or several bearing it, or no
  Accessibility, and Open raises Alacritty as an app and the reply fails.
- **Open** raises that window and waits until Alacritty is in front with that
  window focused. Openbar takes the activation first and hands it over
  (`ActivationHandoff`), since macOS refuses an app in the background that
  activates another.
- **Reply and keys:** the same, then a paste (⌘V, Alacritty's default) per
  image path and one for the text, then Return; keys and Ctrl+C go one by one.
  Every key goes to Alacritty's process only (`CGEvent.postToPid`), and before
  each step Alacritty must still be in front with the session's window
  focused, or nothing more is typed. The clipboard is put back as it was, every
  type of every item, and emptied when it was empty; a clipboard that can't be
  read whole isn't pasted through. The text goes on it marked
  `org.nspasteboard.TransientType`, and Openbar's own history skips it. Then
  the app that was in front comes back.
- **#210:** Alacritty in front with the session's window focused.
- A tmux in Alacritty: its client's window is found the same way.

Checked with Alacritty 0.17.0 built from source (no terminfo, started from
Antigravity's terminal, so it inherited `TERM_PROGRAM=vscode`), three windows
in one process, each running a stand-in that logs what it reads: Open raised
each window from the others and #210 said shown for it alone; replies landed
in the target only as one bracketed paste with the line break kept, then
Return; ↓, 2, n and Ctrl+C reached the right window; the clipboard came back
as it was (a marker text, and an empty one stayed empty); with Chrome in front
before the reply, Chrome was in front after it; a tmux in a fourth window was
opened through its client.

### Windows

Alacritty runs each window's shell under ConPTY, as Windows Terminal does, so
the session's console is reached the same way (`hosts/console.rs`):

- **Reply, keys and Codex** go into the console's input, as for Windows
  Terminal. Nothing comes to the front and the clipboard isn't used.
- **Open** raises the window: the only one of the Alacritty process above the
  session, else the one bearing the console's title when no other does, else
  the console is named with a mark for a moment (`SetConsoleTitleW`, which
  ConPTY passes on to Alacritty), the window bearing it is the one, and the
  console gets its title back. Failing that, the window naming the session's
  folder, as for other terminals.
- **#210:** that window is the foreground window and not minimised.

Checked with Alacritty 0.17.0 (x64, under the ARM64 VM's emulation, with
Mesa's softpipe for OpenGL) and the island over WebView2's DevTools: two
processes, one of them with two windows, every window titled alike: Open
raised each window and #210 said shown for it alone, and a reply landed in
its own console only (`ESC[200~hi …ESC[201~` and Return), the third untouched.

### Linux (X11)

`ALACRITTY_WINDOW_ID` is the X window itself (checked with Alacritty 0.17: the
three windows of one process had three ids, and `xdotool` listed the same
ones).

- **Found** when the session's terminal is Alacritty, the environment names a
  window, X has it, and a process above the session owns it (`_NET_WM_PID`).
  Any other id (stale, or another terminal's) leaves the session as an app,
  which Open raises as before and replies don't reach.
- **Open** raises that window and waits until the window manager reports it
  active and the X input focus is in it.
- **Reply** does the same, then pastes through the clipboard (Ctrl+Shift+V,
  Alacritty's default paste binding) as one paste per image path and one for
  the text, then Return. Before each step the window must still be in front
  with the keyboard: if not, nothing more is typed and the reply fails. Then
  the clipboard is written back as it was, emptied when nothing was on it
  (no window owned it), and the keyboard goes back to the window the island
  took it from, else the one in front before the reply.
- **Keys** (↓, digits, letters, Ctrl+C) are pressed through XTEST the same
  way, one at a time.
- **#210:** the session's window being the active one counts as "in front".

Checked with Alacritty 0.17.0 on Xvfb with xfwm4, three windows in one
process, each running a shell that logs what it reads: Open raised the right
window from either of the others, and 6 replies to varying targets, with
another window in front each time, each landed in the target only and gave
the keyboard back to the window that had it. Then, with Alacritty 0.13.2 on
Xvfb and xfwm4 and three windows in one process, the live tests
(`linux::alacritty::tests::live_*`, which now run GTK's loop for the
clipboard): ↓, 2, n and Ctrl+C reached the target only, a marker on the
clipboard came back after a reply, an empty clipboard stayed empty, and the
keyboard went back to the window in front. Run side by side, a reply and keys
once took the keyboard from each other and a paste landed in the window in
front, so replies and keys now go one at a time (on the Mac too).

### What Alacritty still lacks

- Wayland: there the window id is no X window and nothing outside the
  compositor can raise or type into one window, so Alacritty stays an app
  (raised, no replies).
- A paste binding remapped in `alacritty.toml` isn't read: a reply is sent
  with ⌘V on the Mac and Ctrl+Shift+V on Linux.
- Alacritty with `window.dynamic_title = false` on the Mac and Windows keeps
  its own title, so with several windows in one process none can be told
  apart; Open then raises the app, and on the Mac the reply fails.
- Mac tabs (`CreateNewTab`): a tab that isn't the selected one isn't among
  Accessibility's windows, so it isn't found.

## cmux (#327)

[cmux](https://cmux.com) ([manaflow-ai/cmux](https://github.com/manaflow-ai/cmux),
0.65.2 when this was written) is a Mac terminal built on Ghostty's engine, with
workspaces down the side, split panes and tabs inside each pane. Every
terminal is a surface with a UUID, and cmux puts it in the environment of the
shell it starts: `CMUX_SURFACE_ID`, its workspace (`CMUX_WORKSPACE_ID`), the
control socket (`CMUX_SOCKET_PATH`, `~/.local/state/cmux/cmux.sock` on 0.65)
and the app's identifier (`CMUX_BUNDLE_ID`, which a nightly or a debug build
has its own of). Each shell is a child of the cmux app (`cmux` → `login` →
the shell), so a session is cmux's when cmux is the nearest app above it (in
the Dock or in the menu bar only), with no multiplexer server between, and the
session runs on the surface's own terminal device, the one of the `login`
cmux started: a program with terminals of its own run in a cmux pane (an
editor's terminal, GNU screen) puts the session on another, which a paste
into the surface wouldn't reach. `login` runs as root, so the walk up and the
devices come from the kernel's process table. Open and Reply go by the
surface id, never by what is in front, and a moved surface keeps its id.

cmux answers on that socket, one JSON request per line, the same way Herdr's
does. Who may connect is cmux's Settings › Automation › Socket Control Mode
(`automation.socketControlMode` in `~/.config/cmux/cmux.json`):

| Mode | Openbar |
|---|---|
| cmux processes only (the default) | turned away (`ERROR: Access denied - only processes started inside cmux can connect`), so AppleScript is used |
| Automation mode: other apps of the same Mac user | the socket is used, and nothing is asked |
| Password mode | turned away (a plain `ERROR: Authentication required` line, or a JSON refusal), so AppleScript is used |
| Full open access | the socket is used |
| Off | no socket, so AppleScript is used |

cmux also carries Ghostty's AppleScript dictionary: windows, tabs (cmux's
workspaces) and terminals, whose ids are the surface and workspace ids. From
another app it needs the Automation permission macOS asks for once, as for
Terminal, iTerm2 and Ghostty; onboarding lists cmux among those terminals when
it is installed. The socket is only ever one of the person's own (checked with
`lstat`), as for Herdr; the per-surface `CMUX_SOCKET_CAPABILITY` in the same
environment is never read.

- **Open** brings cmux forward (Openbar takes the activation and hands it
  over, since cmux keeps its socket commands from activating it), then
  `surface.focus` selects the surface's workspace, focuses its pane, selects
  it among the pane's tabs and makes its window the key one when cmux has
  several. Through AppleScript, `focus terminal id "<surface>"` does the same.
  A surface cmux no longer has leaves cmux in front.
- **Reply:** `terminal.paste` with `submit_key` `none`, which is Ghostty's
  paste, bracketed when the program asks for it, once per image path and once
  for the text, then `surface.send_key` `enter`. Through AppleScript,
  `input text` (the same paste) and `perform action "text:\x0d"`, which
  says whether cmux took it. Neither moves cmux's focus. When the socket
  turns Openbar away before anything was typed, the whole reply goes through
  AppleScript; once something went through the socket, or cmux read a request
  and didn't answer in time (it may still act on it), a failure ends the
  reply rather than typing it twice.
- **Keys** (↓, digits, letters, Escape for Stop) go as the bytes a terminal
  sends for them, through `surface.send_text` (`surface.send_key` knows no
  digits), and Ctrl+C as `surface.send_key` `ctrl+c`; through AppleScript,
  all of them as Ghostty's `text:` action.
- **#210:** cmux is the app in front with its window on screen, and the
  surface is the focused one of cmux's key window: `system.identify`'s
  `focused` and `window.list`'s `key` (with no window key, which happens when
  cmux is unhidden by a script, cmux's focus counts when it has one window,
  and can't tell with several), or AppleScript's `focused terminal of selected
  tab of front window`. Without socket access, and before the
  Automation permission was given, this never asks for it: the sound plays.
- **A tmux, zellij or Herdr in a cmux pane** is the inner terminal: its
  sessions are its own, and Open brings its client's cmux surface forward
  the way a session in it would be ("tmux in cmux").

### cmux's own alerts

cmux wraps `claude` in its terminals (its `claude` shim adds cmux's hooks with
`--settings`) and alerts when an agent waits for a permission
(`notifications.agentPermissionPrompt`, on by default), with a sound
(`notifications.sound`). It leaves the sound out while that pane is focused
(`notifications.soundWhenFocused`, off by default), which is when Openbar's
waiting sound stays quiet too (#210). With the pane elsewhere both sound. To
hear only one:

- Openbar's: in cmux, set the notification sound to None (`"notifications":
  { "sound": "none" }`), or only Claude Code's "needs input" sound
  (`"soundOverrides": { "claude": { "needsInput": { "sound": "none" } } }`
  under `notifications`), or turn cmux's Claude Code hooks off
  (`"automation": { "claudeCodeIntegration": false }`).
- cmux's: in Openbar, Settings › Sessions › Sounds, set Permission request
  and Question to None.

cmux also alerts when an agent finishes a turn (`agentTurnComplete`) and
when one has sat idle for a minute (`agentIdleReminder`), both on by default;
Openbar's Turn finished sound is off unless you pick one, and its reminders
are its own setting.

### What was checked

cmux 0.65.2 from its release disk image, with stand-in sessions (a Node
program that registers like Claude Code, asks for bracketed paste and logs
every byte it reads): two in split panes of one workspace, one in a second
workspace, one in tmux in a third, and a second cmux window. An isolated test
copy of Openbar, through its island (Accessibility presses), with cmux in
Automation mode:

- Before the change (main), a probe built from the app's sources classified
  every one of them as Ghostty.
- Each row carried a "cmux" chip (the one in tmux a "tmux" chip, "tmux in
  cmux"). Open from another workspace, and from the other cmux window,
  brought cmux forward on the session's workspace and pane each time, its
  window the key one; for the tmux session, on the tmux pane's surface.
- A reply to each of the four reached its own pane only, as one bracketed
  paste and a return, with cmux's focus on another workspace before and after,
  and with cmux hidden. Stop sent Escape to its pane only; ↓, digits,
  letters and Ctrl+C arrived as typed.
- With cmux in front and one pane focused, that session waiting made no sound
  and another one waiting did; with cmux behind another app the focused one
  sounded too.
- The AppleScript Openbar sends (`focus terminal`, `input text`, `perform
  action`, the front window's focused terminal) ran inside cmux, where cmux
  scripting itself needs no permission, with the same results. From Openbar
  it waits on the Automation permission, which is the person's to give, so
  that path was not run from outside cmux.

### Windows and Linux

cmux runs on the Mac only (its FAQ: "macOS only, for now"; its releases ship
macOS disk images, and the Linux files there are daemons for `cmux ssh`), so
nothing changes on Windows and Linux. A session on a remote machine reached
from a cmux workspace (`cmux ssh`) is a remote session as before.

## Warp (#325)

Warp has no scripting that types into a tab: no AppleScript dictionary, its
URI actions (`new_tab`, `new_window`, `launch` …) only open things, and its
local control CLI (`warpctrl`, off unless turned on under Settings >
Scripting, and off on Windows) lists windows, tabs and panes without a
process, device or folder to tie them to a session, and only stages text in
Warp's own input editor. Accessibility shows Warp's windows, each titled
after its focused pane, and no tabs (UI Automation on Windows shows the
windows and nothing in them).

What Warp does give: every process it starts in a pane has
`WARP_TERMINAL_SESSION_UUID` and `WARP_FOCUS_URL` (`warp://session/<id>`)
in its environment, made for notifier scripts to jump back to the pane
(warpdotdev/warp#11130, merged in May 2026; checked on the December 2026
release). Opening that link makes the running Warp find the pane by its
persistent id across its windows, bring the window forward, select the tab
and focus the pane. The island takes it only in that exact form (a `warp…`
scheme, `session`, 32 lower-case hex digits, and the same id as
`WARP_TERMINAL_SESSION_UUID`), and gives it only to the Warp the session
runs in.

The pane is named by the session's own environment, so two tabs in one
folder or with one title are never mixed up. On the Mac and on Linux the
reply then has to go through the keyboard, so before anything is typed the
island checks the pane really is the one with it: it writes a one-off mark
into the pane's title through the session's terminal device (`CSI 22 t`,
`OSC 2;<mark>`, then `CSI 23 t` gives Warp's title back from its title
stack, which Warp keeps), and exactly one Warp window, the focused one of
the app in front, has to bear it. A window's title is its focused pane's: in
a tab split in two, a mark written to the other pane never reaches it.

Nothing is typed there, and the reply field says why, when:

- no Warp window bears the mark after Open, because Warp didn't bring the
  tab forward or keeps a name of its own on it ("Couldn't tell that this
  session's Warp tab is in front, so nothing was typed"),
- more than one window bears it ("More than one Warp tab looked like this
  session's"), checked again a moment after it first shows,
- the session isn't what its tab runs in front: a session suspended
  (Ctrl+Z) while another program, another agent say, runs in the same tab
  would get its keys ("Something else runs in front of this session in its
  Warp tab"). This is checked before every step too.

The island stays open while a reply brings Warp forward, so the reason shows
where the reply was typed; the app that was in front comes back after. On
Windows and Linux it closes once the reply went in.

### Mac

- **Found** when `TERM_PROGRAM` is `WarpTerminal`, the environment holds a
  focus link, the session has a terminal device and the nearest app above it
  is Warp (`dev.warp.Warp-Stable`, or another channel's `dev.warp.Warp-*`).
- **Open** opens the link with the very Warp app the session runs in
  (`NSWorkspace` with that app's bundle, so a Warp copy LaunchServices hasn't
  registered for `warp://` takes it too), handing Openbar's activation over
  first, and waits until Warp is in front.
- **Reply and keys:** Open, then the mark has to settle on the focused
  window; then a paste (⌘V) per image path and one for the text, then
  Return, every key sent to Warp's process only, and before each step Warp
  must still be in front with the marked window focused. The clipboard comes
  back as it was (as for Alacritty: every type of every item, emptied when it
  was empty, the text marked `org.nspasteboard.TransientType`), then the
  title, then the app that was in front. One reply at a time, shared with
  Alacritty's; a look for #210 doesn't mark a title while a reply does.
- **#210:** Warp in front and its focused window bearing the session's mark.

### Windows

Warp runs each pane's shell under its own ConPTY (it ships `conpty.dll` and
`OpenConsole.exe`), so replies, keys and Codex go into the session's console
exactly as for Windows Terminal: nothing comes to the front, the clipboard
isn't used, and no other tab can catch them. Agents whose terminal UI reads
keys get plain keys there, as in Windows Terminal. Open gives the focus link
to Warp's own `warp.exe`, which hands it to the running Warp over its named
pipe and exits; the window bearing the console's title, marked for a moment
with `SetConsoleTitleW` (ConPTY passes it on to Warp), then comes forward.
A session with no link takes replies the same way; Open then raises the
window showing it. **#210:** Warp's window in front bears the marked title,
and no other one.

### Linux (X11)

- **Found** when the session is under Warp's processes (`warp` and its
  terminal server) on the terminal of the pane's own shell (an xterm or
  another app started from a Warp tab gives its sessions a terminal of its
  own), the environment holds a focus link, and Warp shows its windows on
  the X server. A Warp running natively on Wayland has no X windows; it
  stays an app there, raised, with the tmux and zellij hint.
- **Open** gives the link to Warp's own program (`/opt/warpdotdev/…/warp
  <link>`, the path without " (deleted)" after an update replaced it),
  which hands it to the running Warp and exits, then finds the window
  bearing the mark and activates it if the window manager kept another in
  front.
- **Reply and keys:** the same, then the window bearing the mark is
  activated and must have the X input focus, keep the mark and be the only
  one bearing it before every step of the paste (Ctrl+Shift+V, Warp's
  default) and Return; then the clipboard, the title and the keyboard come
  back, as for Alacritty. The keyboard also goes back when nothing was typed.
- **#210:** the active window is Warp's and bears the session's mark.
- A tmux in a Warp tab: Open brings its client's Warp tab forward.

Checked with Warp v0.2026.12.02.08.21.stable_02 (no account: the first
start's "Skip" and "Skip for now"):

- Mac (macOS 26.6), through an isolated test copy's island driven by
  Accessibility presses, Warp started with a clean environment, three
  stand-in sessions in three tabs of one window, two more windows (one tab
  running a stand-in suspended behind another, one tab with its own name):
  Open from the island, with Finder in front, brought Warp forward on each
  of the three tabs in turn; a two-line reply to one of them, with another
  tab in front, arrived in that tab only as one bracketed paste
  (`ESC[200~Reply typed in the island\rsecond lineESC[201~`) and `\r`, the
  clipboard came back as it was and Finder came back to the front. The
  suspended session got nothing and the island said "Something else runs in
  front of this session in its Warp tab, so nothing was typed"; the tab with
  its own name got nothing and the island said "Couldn't tell that this
  session's Warp tab is in front"; with a helper giving the same mark to
  another Warp window the moment it showed, nothing was typed and the island
  said "More than one Warp tab looked like this session's". Each time the
  island stayed open with the reason under the reply. The waiting sound
  stayed quiet for a session waiting with its own tab in front (twice) and
  played for one waiting behind another tab or with Finder in front. A real
  Claude Code 2.1.318 against a local mock server got a two-line reply the
  same way.
- Windows 11 ARM64 (the VM, Warp's arm64 installer): three stand-ins in
  three tabs of a launch configuration, and the island built from this
  branch, driven over WebView2's DevTools. Open on each session in turn
  brought Warp's window forward with that session's tab selected, and
  `sessions_terminal_shown` said yes for that tab only (no for all three
  while another window was in front); a two-line reply to one tab, with
  another tab in front, arrived in that tab only as
  `ESC[200~reply from the Windows island\nsecond lineESC[201~` and `\r`.
- Linux (arm64 VM, Xvfb with xfwm4, the arm64 .deb): three stand-ins in
  three tabs, a fourth tab with one stand-in suspended behind another. The
  live test `linux::warp::tests::live_warp_replies_land_in_their_own_tab`
  opened each tab in turn and `shown` said yes for it and no for another; a
  two-line reply, with another tab in front, reached its tab only as one
  bracketed paste and a return, and the clipboard came back; ↓ reached its
  tab; the suspended session got nothing and the reason "taken".

### What Warp still lacks

- A Warp from before May 2026 sets no focus link. On the Mac and Linux, Open
  raises Warp and replies reach a session there only inside tmux or zellij,
  which the reply field says; on Windows replies still go into the console.
- A tab given its own name in Warp keeps that name over the terminal's
  title, so the mark doesn't show and nothing is typed on the Mac and Linux
  (checked with a launch configuration's `title:`); Open still lands on it.
- Replying from another tab of Warp leaves Warp on the session's tab: the
  island can't know the other tab's link to go back to.
- Native Wayland on Linux (above). Warp Control (`warpctrl`) isn't used: it
  needs Scripting turned on and can't tell which tab holds a session.

## GNOME Terminal, Konsole, Xfce Terminal and Ghostty on Linux (#540)

One process of these terminals owns several windows, a window shows several
tabs, and none of the four types into a tab for another program. So it works
as for Warp on Linux: select the tab, find the one window showing it, paste,
press Return.

- **Found** when the session's nearest terminal is one of the four, the
  session runs on the terminal device of the tab's own shell (an xterm or an
  editor started from a tab gives its sessions a device of their own), and
  the terminal shows its windows on the X server. One running natively on
  Wayland stays an app, raised, with no replies.
- **Selecting the tab:**
  - GNOME Terminal: the id in `GNOME_TERMINAL_SCREEN` goes to its search
    provider (`org.gnome.Shell.SearchProvider2.ActivateResult`), the way a
    click on a result of GNOME Shell's search shows a tab.
  - Ghostty 1.4: the id in `GHOSTTY_SURFACE_ID` goes to its
    `present-surface` action, the way a click on its notification does.
  - Konsole: `setCurrentSession`, with `KONSOLE_DBUS_SERVICE`,
    `KONSOLE_DBUS_WINDOW` and `KONSOLE_DBUS_SESSION`, once the bus name is
    checked to be the terminal's own process.
  - Xfce Terminal has nothing to ask, and Ghostty before 1.4 sets no id:
    there the tab has to be the selected one.
- **Which window shows it:** a one-off mark is written as the tab's title
  through the session's terminal device, exactly one window has to bear it,
  and it is checked again a moment later. Until the mark shows, it is
  written again every 100 ms, since a session may title its tab itself
  meanwhile (Claude Code does about every second while it works); Warp on
  Linux does the same. GNOME Terminal and Xfce Terminal give the title back
  from their title stack (`CSI 22 t`, `CSI 23 t`). Ghostty keeps no title
  stack, so the title its window had is written back (for a tab that never
  showed the mark, the name of the program in it). Konsole's titles are left
  alone: it says which session has the keyboard (`currentSession`), and
  `WINDOWID` names its window.
- **Reply and keys:** before every step the window has to be the active one
  with the X input focus and still show the tab, and the session has to be
  what its tab runs in front. Before the first one, no other program may
  hold the whole keyboard (a locked screen does, and would get the keys):
  else nothing is typed and the reply says it couldn't be sent. The look at
  the tab takes a moment, so who has the keyboard is asked last, with the X
  server held until the key is in: no other window can get it.
- **Keys the person holds** (Shift, Ctrl, Alt, Super: still down after the
  shortcut that sent the reply, or already for Alt+Tab) would turn the paste
  into another key and Return into a line break. Every step waits up to a
  second for them to be let go, and nothing more is typed when they aren't.
- **Control characters** other than line breaks and tabs are left out of a
  paste. Copied along with a terminal's output, they make Konsole and Ghostty
  ask before they paste, and the words would never arrive.
- **A paste** goes in only while the terminal answers a ping
  (`_NET_WM_PING`), asked once before and once after the short wait that
  follows the copy. No answer within 2 seconds and nothing is typed: GNOME
  Terminal pastes nothing until it has looked at a new copy, and a stuck
  terminal would paste later what the clipboard holds by then. The window
  and the tab are looked at again right before the shortcut. Alacritty and
  Warp on Linux share this (Warp only if it takes pings; not run). Code:
  `caught_up` in `linux/x11.rs`, `paste` in `linux/alacritty.rs`.
- **Return** is pressed only after the terminal has read the reply from the
  clipboard. When it doesn't within 2 seconds, nothing more is typed and the
  reply fails. Ghostty hears of a new copy a moment later and until then
  gives Ctrl+Shift+V to the program in the tab, so it gets 200 ms before the
  shortcut. It also puts the words in a moment after it read them, and
  takes a key first when it is stuck right then, so Return waits for the
  answer to a ping too. When the window or the tab is lost after the terminal has read
  the words, Return isn't pressed: they are in the session's prompt, and the
  reply says they weren't sent (`notReturned`), for every agent and for a
  teammate. Alacritty and Warp on Linux share this typing code, so the wait
  for the read and the keyboard check apply to them too.
- **Xfce Terminal's question.** Before it pastes a line break it asks in a
  dialog over the window, and the island answers. "Paste" has the keyboard
  there, so Return says yes. In 1.1.4 "Cancel" has it, and the paste is
  tried once more with Tab and Return. The terminal's own copy after a yes
  tells which happened, and stays out of Openbar's clipboard history. With
  the question turned off in its preferences the paste goes straight in.
- **After:** the clipboard and the title come back. The tab that was
  selected before comes back only once the terminal answered another ping,
  because its answer comes after every key it was sent: a terminal stuck for
  a moment would otherwise get the last key after the switch, in the other
  tab. With no answer within a second, the tab stays on the session's. The
  keyboard goes back last, since Konsole says which session has it only
  while its window does. After a reply or a key that went in, it goes to the
  window the person was in: the one the island took it from, or for the tray
  panel the last app's window in front. After a refusal it goes to the
  island or the tray panel, so typing on goes into the field. A window the
  person went to meanwhile keeps it. Ghostty can't say which tab was
  selected, so it stays on the session's tab. Code: `in_tab` in
  `linux/mark.rs`, `give_back` in `linux/alacritty.rs` (Alacritty and Warp
  on Linux share it).

When the island isn't sure before a paste, nothing is typed and the reply
field says why, with the terminal's name: "Couldn't tell that this session's
Xfce Terminal tab is in front, so nothing was typed", "More than one … tab
looked like this session's", "Something else runs in front of this session
in its … tab". The island stays open then, so the reason shows where the
reply was typed, and the words stay in the field. Once a reply went in, it
closes, as it does for any app that comes forward
(`src/sessions/typing.ts`). The same rule covers Stop, Compact, ending a
command left running and a reply to a teammate, in every terminal that has
to come forward (Alacritty and Warp too). The sessions' tray panel (#331)
follows it as well: it closes when another app takes the keyboard, but stays
open while something is being typed into a terminal, closes once that went
in, and stays open with the reason and the words when it didn't
(`src/sessionsPanel/Panel.tsx`). Open still raises the window the tab was
opened in (`WINDOWID`), else the terminal's window naming the folder.

### What was checked

On Arch Linux under Xvfb with xfwm4: GNOME Terminal 3.60.0, Konsole 26.12.0,
Xfce Terminal 1.2.0 and 1.1.4, Ghostty 1.4.0 and 1.3.1, each as one process
with two windows, one of them with two tabs, and a stand-in session in every
tab that logs what it reads. The live test
`linux::tabs::tests::live_tabs_take_their_own_replies` opened each session,
then sent it a two-line reply and pressed ↓ with each of the other two
sessions in front, six replies a run. Only that session read them, as one
bracketed paste and `\r` (Ghostty keeps `\n` for the line break in a paste,
the others make it `\r`), the hidden tab included where the terminal can be
asked. The clipboard, the window in front and the tab before came back, and
nothing of it reached Openbar's clipboard history. A hidden tab in Xfce
Terminal and in Ghostty 1.3.1 got nothing and gave the reason. With another
program holding the keyboard nothing was typed. Not checked: other window
managers, KDE's and GNOME's own sessions, Flatpak and Snap builds.

The same live test ran with sessions that change their own title every second,
and with an empty clipboard, which is empty again after.

It also passes in all six versions and in Alacritty while the terminal is
frozen for 150 of every 200 ms. With keys still waiting in a frozen GNOME
Terminal, the last one went to the other tab 10 times in 10 when the tab was
switched back at once, and never (0 in 10) when the answer to the ping was
waited for. With Ghostty 1.3.1 frozen right after it read the words, Return
overtook them 15 times in 20, and never (0 in 20) when an answer was waited
for.

Through the island itself, with real Claude Code 2.1.357 sessions answered
by a stand-in for its API, in GNOME Terminal 3.60.0, Konsole 26.12.0, Xfce
Terminal 1.2.0 and Ghostty 1.4.0: a reply to a tab in the window behind (a
hidden one except in Xfce Terminal) reached only that session, the window in
front came back, and Open showed the tab. In Xfce Terminal this also held
while Claude Code was working: the reply was queued in its session. A
session suspended with Ctrl+Z got nothing and gave the reason. With Xfce
Terminal's paste question turned off, replies went in too. A reply refused
in the island (a hidden tab in Xfce Terminal) left it open with the reason
and the words, typing went on in the field, and a click on the terminal
closed it. Stop on a working session, in Xfce Terminal's selected tab and in
a hidden GNOME Terminal tab, stopped it, and the window in front came back.
From the tray panel, a reply to a hidden GNOME Terminal tab went in, the
panel closed and the window in front came back; one refused in Xfce Terminal
left the panel open with the reason.

### What they still lack

- A hidden tab in Xfce Terminal and in Ghostty before 1.4 takes no reply
  (Open raises its window).
- A tab with a fixed title keeps it, so the mark doesn't show and nothing is
  typed.
- A Konsole tab dragged to another window takes no reply, as `WINDOWID` and
  `KONSOLE_DBUS_WINDOW` still name the old one.
- Which tab is in front (#210) isn't told, so the waiting sound plays as
  before.
- Wayland (above).

## Windows Openbar opens on Linux

For a new session, one brought back and an attach, Openbar opens a terminal
window, and which terminal that is, is the person's choice. Most of them type
for no other program, or only on X11, with the window in front and the screen
unlocked: a session asked for from a phone couldn't be written to from there.
So in the windows it opens, Openbar runs the agent in a small program of its
own.

- **The program** (`linux/own_window/helper.rs`, which `build.rs` compiles)
  is called with a socket and the agent's command line. It opens a second
  terminal device and runs the agent on it. Keys, output, the window's size,
  the terminal's settings and the exit code pass through as they are. It
  takes about 700 KB of memory.
- **The app carries it inside** and puts it at `~/.openbar/openbar-window`,
  again when an update brings another one. Where it can't run (a home folder
  mounted `noexec`) the window opens without it, and replies go by the
  terminal as in any other window.
- **Reply and keys** go in on the socket, `~/.openbar/windows/<id>.sock`,
  which only the person's account can open: a paste (bracketed once the agent
  asked its terminal for that, and without control characters), Return, and
  arrows in the form the agent asked for.
- **Found** by `OPENBAR_WINDOW`, which names the socket, when the process that
  answers there is above the session and the session runs on the device that
  process opened. An editor, a terminal or a multiplexer's server started from
  the window keeps the variable and isn't in it.
- **Who may type:** the person's own programs, but not what runs in the
  window, so that no agent answers its own questions there by accident. It is
  no wall: a program that sets out to get past it can, as on X11 it can press
  keys for any window.
- **kitty with remote control and WezTerm** keep their own way in, which shows
  what is on the screen as well.
- **An attach** runs in such a window too, but its session doesn't: that one is
  written to as every background session is.
- **Open**, and which tab is in front, are asked of the terminal around it.
- **Ctrl+Z** would leave the window stopped for good, with no shell to type
  `fg` in, so the agent goes on.

## Orca (#570)

[Orca](https://github.com/stablyai/orca) is a free, open source desktop app
(Mac, Windows, Linux) that runs several coding agents side by side, each in
a git worktree of its own, in terminal tabs it splits into panes. Sessions
started in it show up whatever Orca does, since the hooks belong to the
agents; Allow and Deny need nothing of Orca. Open and Reply go through Orca.

- **Which terminal.** Every terminal Orca starts gets `TERM_PROGRAM=Orca`,
  its handle (`ORCA_TERMINAL_HANDLE`, `term_…`) and Orca's data folder
  (`ORCA_USER_DATA_PATH`, else Orca's default: `~/Library/Application
  Support/orca`, `%APPDATA%\orca`, `~/.config/orca`). Orca runs its
  terminals from a daemon of its own (launchd keeps it on the Mac), detached
  from the app so they outlive a restart, so the app is no ancestor of the
  session. The variables count only when no other terminal or editor is the
  nearest app above the session (Mac: nothing in the Dock but Orca, and the
  session on the device of the shell Orca started; Windows and Linux: no
  terminal or editor `classify` knows; `Orca.exe` and `orca-ide` are
  Orca's). A tmux, zellij or Herdr started in an Orca terminal is the inner
  one and wins, as everywhere; Open then brings Orca forward on the tab its
  client runs in.
- **How it is reached.** Orca's own `orca` CLI talks to the app through a
  socket the app names in `<data folder>/orca-runtime.json`, with the
  app's pid and a token: a unix socket on the Mac and Linux, a named pipe on
  Windows. One JSON request per line
  (`{"id","authToken","method","params"}`), one answer line per request,
  keep-alive lines (`{"_keepalive":true}`) aside. Openbar speaks it
  directly, so no `orca` binary has to be found. The token goes only to a
  socket of this user's (`lstat`), and on Windows only to a pipe served by
  the process the file names, whose program is `Orca.exe`
  (`GetNamedPipeServerProcessId`); the file has to be a plain one of this
  user's.
- **Reply:** `terminal.send` with the handle writes into the terminal as
  typed and doesn't move the focus. Orca writes the text as it is, so each
  image path and the text go as a bracketed paste, then `enter` on its own
  after the look of #497. Keys go as their bytes; Ctrl-C as `interrupt`.
- **Open:** `terminal.show` checks Orca still has the terminal, and
  `terminal.focus` (`navigation: "host"`) switches Orca's window to its
  worktree, tab and pane. Orca's window then comes forward: the app is
  activated on the Mac, and on Windows and Linux the window of the process
  the file names is raised.
- **#210:** a window of Orca's is in front; `window.list` gives the focused
  window's worktree (`view.activeWorkspace.workspaceKey`), which has to be
  the terminal's (`terminal.show`'s `worktreeId`); and in `terminal.list`
  with `includeVisualLayouts`, the terminal is the selected pane
  (`activeLeafId`) of the selected tab (`activeTabId`) of a group there.
  Anything Orca doesn't answer plays the sound.
- The row says **Orca**, as it says tmux, zellij or Herdr.

### What was checked

Built from Orca's source (`stablyai/orca` at v1.4.313, December 2026):
the variables (`src/main/daemon/pty-subprocess/spawn-environment.ts`,
`src/main/ipc/pty/provider/local-configure.ts`), the file and the protocol
(`src/cli/runtime/connection/transport.ts`,
`src/main/runtime/rpc/server/runtime-rpc-request-admission.ts`), and the
methods (`terminal.send`, `terminal.focus`, `terminal.show`,
`terminal.list`, `window.list`). The reading of its file, answers and
layouts is covered by tests (`hosts/orca.rs`, `Tests/OrcaHostTests.swift`).

Run against Orca 1.4.313 itself on Linux (X11, its AppImage), through
`hosts::deliver`, `press`, `focus` and `shown` on a shell in an Orca
terminal: the session is found as Orca's from its variables (the app's
process is `orca-ide`, its terminals hang off its own daemon); a reply and a
two-line reply run, in the selected tab and in a tab behind another one; a
refused Return leaves the text unsent; Ctrl-C stops what runs; Open switches
Orca to the terminal's tab and raises its window; #210 says hidden while
another app or another of Orca's tabs is in front, and shown after Open.
Not yet run on the Mac or Windows.

### What Orca still lacks

- A terminal on another machine Orca reaches over SSH, or in WSL, has a
  handle the local Orca knows but runs elsewhere; Open and Reply still go
  through the local Orca, untested.

### Agent chats and bots (#630)

In its agent chat, and for its bots, Orca runs Claude Code and Codex without
a terminal: Claude Code as `stream-json`, Codex as an app-server of the
chat's own. There is no console and no `ORCA_TERMINAL_HANDLE`, so these
sessions used to say "Replies aren't available". They are reached by the
chat's id instead.

- **Which chat.** `ORCA_AGENT_SESSION_ID` (8 to 128 letters, digits, `-` and
  `_`), `ORCA_STRUCTURED_SESSION=1` and an absolute `ORCA_USER_DATA_PATH`.
  Whatever the agent starts inherits all three, so going up from the session
  there must be Orca (or its `orca-provider-exec`) before any other agent. The
  row has a chat bubble with **Orca** in place of a terminal's name.
- **Reply:** `agentSession.send` with the message: each picture as an
  `image-ref` block with its path, then the text (a BMP goes as a PNG, since
  Orca's Claude chats read none). The chat takes it whole, so there is no
  Return to press after it; the look of #497 goes before all of it, and a
  session that asks something gets nothing. `delivery: "queue-if-active"`
  keeps a message to a working chat until its turn ends, as Orca's own field
  does; without it Orca ends the step that runs.
- **What Orca checks.** A change carries an envelope: the chat's id, an
  operation id (13 digits of milliseconds, 32 hex digits) and the SHA-256 of
  `{"fields","method","sessionId"}` as JSON with sorted keys and no spaces.
  Orca knows a message by its operation id, so one that got no answer in 8
  seconds is asked about once more without being written twice.
- **Not sent.** An answer can carry its own refusal inside (`result.ok`
  false). Orca also says yes before the agent has seen the message, so
  Openbar looks at `agentSession.history` for up to 2 seconds: a message whose
  `dispatchState` becomes `rejected` (`/clear`, a picture it can't read) counts
  as not sent and stays in the reply field.
- **Send when done** and **Compact** go the same way. The phone's `/model`
  works too; its `/mode` isn't offered, as Claude Code takes `/plan` and
  Shift+Tab in a terminal alone.
- **Stop:** `agentSession.cancel`, as the chat's own Stop button, with the
  fence of the chat's current run (`agentSession.history`). Orca ends the
  agent's process with its turn, so the row goes away until the next message
  in Orca starts the agent again.
- **Open:** `agentSession.reveal` selects the chat's tab but leaves the window
  on the workspace it shows. When that is another one, `worktree.activate`
  switches first, or `bots.chats.open` for a bot's chat, whose workspace is a
  plain folder. Switching brings back the tab last used there, so the chat is
  revealed again once `window.list` says the window has switched. For a chat in
  a plain folder that is no bot's, Orca has no call that switches: Orca comes
  forward with the chat selected in its workspace, and you click that workspace.
- **Approvals and questions** in Claude Code's chats are answered on the island
  through its hooks, which run there as in a terminal; Orca then closes its own
  card as cancelled. Orca's `agentSession.respondToApproval` and
  `respondToQuestion` refuse a program on this computer ("Only a person using
  Orca desktop or mobile can answer agent session prompts"), and Openbar
  doesn't try them. So without the hooks (Settings › Agents › Hooks), and in
  Codex's chats, an ask is answered in Orca.
- **Bots.** A bot's own chats are chats like any other. Its seat in a group
  room (`bot-group-…`) takes no reply from outside, as Orca refuses one that
  doesn't go through the room; Open and Stop work.
- **Codex chats.** Codex's shared server doesn't list them, so Openbar finds
  the chat's own app-server and reads its row from the rollout: on Windows and
  Linux the one whose `runtime_workspace_roots` holds the chat's scratch folder
  (`chat-scratch/`, then the first 32 hex digits of the id's SHA-256). A chat
  with full access, Orca's default, names no such folder, so there, and on the
  Mac, it is the rollout the app-server has open (`/proc/<pid>/fd`, the Restart
  Manager on Windows, `proc_pidinfo` on the Mac). Chats that share one
  app-server can't be told apart and aren't listed.

What was checked: Openbar beside Orca 1.4.323 with Claude Code and Codex, on
Ubuntu 24.04 (X11), Windows Server 2025 and macOS 26 (Apple silicon), with a
stand-in for the model. On each: the row; a reply with line breaks, quotes,
accents and an emoji arriving unchanged; a picture; an approval and a question;
Send when done; a reply to a working chat; `/clear` refused; Stop, and the chat
going on after it; Compact; Open from another workspace, for a bot's chat too;
#210; a `claude` started by the chat's agent told apart; Codex chats with and
without full access; and an Agent Teams pane. A `claude` left in the background
was run on Linux and the Mac. On the Mac the replies and answers were handed to
the app's own services; on Linux and Windows they were typed and clicked on the
island. Not run: a bot's seat in a group room.

## Stop and Compact (#309)

A Claude Code session on the island's page, and its row, can be stopped and
compacted without finding its terminal.

- **Stop** presses Escape in the session's terminal, which interrupts the turn
  the way Claude Code's own key does: the session stays alive and takes the next
  prompt. It sits in the reply bar on the session's page, where Send is, while
  the session works and nothing is written; the list's rows and the page's
  header only say "Stopped by you" afterwards. The button is held for half a
  second, so a click does nothing; a
  screen reader's press (VoiceOver, Narrator) stops at once, since it can't be
  held and is never a stray one. It is shown only where the island can press
  Escape on its own: tmux, zellij, Herdr, cmux, WezTerm, kitty (with remote
  control on the Mac), Alacritty, GNOME Terminal, Konsole, Xfce Terminal and
  Ghostty on Linux, iTerm2 on the Mac, Windows Terminal and the console, and a
  JetBrains terminal with the plugin. A chat of Orca's has no terminal: Orca
  stops its turn ([above](#agent-chats-and-bots-630)). Only for a session that is working,
  and never while a permission dialog or a question waits: there Escape would
  answer it, which is Deny's job. Where it can't be shown, a working Claude
  Code session says "Stop it in its terminal". The row then says "Stopped by
  you" until its next turn.
- **A turn stopped before Claude wrote anything** leaves no answer in the
  transcript, and Claude Code puts its prompt back in the input. Openbar counts
  such a turn as stopped, not finished, and clears the prompt once the
  registry shows the session at rest, waiting up to 3 s for it and clearing
  nothing after that. Ctrl-U clears one row as wrapped on screen and a line
  break takes a press of its own, so it presses once for each row, counted
  20 columns wide, and each break, with two to spare: 40 when the prompt's
  words aren't read, 400 at most. It never presses into a dialog, and skips
  the clearing when Claude Code writes that it took the turn as interrupted
  (then it put nothing back). A reply sent meanwhile waits for it.
- **Terminal on the Mac** gets no Stop: its `do script` always sends a return
  after the text, and Escape with a return in one write reaches Claude Code as
  Option-Return, which breaks the line in the prompt and leaves the turn
  running (checked with Claude Code 2.1.318). Compact works there, as replies do.
- **Compact** types `/compact`, with the note you give after it, as a reply, so
  it reaches the same places replies do, and only while the session isn't
  working. It sits under the context figures on the session's page.
- Checked end to end with Claude Code 2.1.318 against a stand-in API: a turn
  that only writes and a turn running a long Bash command both stop, the
  command's process ends, and the session takes the next prompt; `/compact`
  with a note compacts. On the Mac in tmux, on Windows in Windows Terminal.
- Claude Code only for now. Codex (`turn/interrupt`, `thread/compact/start`),
  `claude --bg`, OpenCode and the other agents follow; so does the optional
  shortcut in Settings.

## JetBrains IDEs (#329)

JetBrains has no outside scripting for its terminal, so Openbar carries a
small plugin for every IDE on the IntelliJ Platform, 2025.1 and later
(`Tools/JetBrainsBridge`). Settings › Sessions lists the IDEs it finds,
each with Install, Update and Remove; the IDE loads or drops the plugin
when it restarts. Openbar updates a plugin it installed when a newer one
ships, and takes it out of every IDE when Openbar is uninstalled.

- **Finding the IDEs.** Every IDE on the platform carries a
  `product-info.json` (in `Contents/Resources` on the Mac, beside `bin`
  elsewhere) naming the product, its settings folder (`PyCharm2026.3`) and
  its launcher. The plugin goes into `~/Library/Application
  Support/JetBrains/<folder>/plugins` on the Mac,
  `%APPDATA%\JetBrains\<folder>\plugins` on Windows and
  `~/.local/share/JetBrains/<folder>` on Linux (`Google` instead of
  `JetBrains` for Android Studio). The Mac asks LaunchServices and looks in
  `/Applications`, `~/Applications` and the folder Toolbox used before 2.0;
  Windows in `Program Files\JetBrains`, `%LOCALAPPDATA%\Programs` and
  Toolbox's apps folder; Linux in `/opt`, `/snap`, `~/.local/share/JetBrains/Toolbox/apps`
  and a few more. Gateway and the remote development client are left out.
- **Telling a session in one.** On the Mac, `TERMINAL_EMULATOR` and the app
  responsible for the process, then the IDE process found above the session.
  On Windows and Linux, the IDE's launcher among the session's ancestors
  (`pycharm64.exe`, `pycharm`), or on Linux a `java` whose runtime sits in an
  IDE's install; the IDE's own name comes from its `product-info.json`.
- **The plugin.** One process serves all the IDE's project windows. It
  answers the requests the VS Code bridge answers (`ping`, `focus`, `send`,
  `send-images`, `steps`) and one more, `shown`, for the waiting sound. A
  request names the session's shell, or all its ancestors on Windows and
  Linux, and only the IDE holding that shell's tab says yes. It finds the
  tab by the pid of its shell, in the classic terminal (JediTerm, whose pty
  it writes to) and in the reworked terminal of 2025.3 and later (whose
  classes it reaches through the loader of an open tab, since a plugin
  outside JetBrains can't name that module). It listens on
  `~/.openbar/terminals/<pid>.sock` on the Mac, a folder only its owner can
  open; on Linux on a socket in the runtime folder, and on Windows on a port
  of the loopback address, each with a random key in
  `Openbar/terminals/<pid>.json` that every request has to bring. Nothing is
  read from the terminals or the projects.
- **Open.** The IDE comes forward first (on Windows the island lets it,
  `AllowSetForegroundWindow`), then the plugin raises the tab's project
  window, opens the terminal tool window and selects the tab. Without the
  plugin, a project folder is only ever given to the IDE when Claude Code's
  JetBrains plugin lists it as open in that very IDE process, so Open never
  opens a project or a window; otherwise the IDE's window whose title names
  the session's folder comes forward.
- **Claude Code's lock file.** `<config>/ide/<port>.lock` also holds the
  token of Claude's own connection to the IDE. Openbar reads the file
  through a type with no field for it (`ClaudeIDELockFile`,
  `jetbrains::ClaudeLock`), so it is never kept or used, and tests check
  that. Folders written WSL-style on Windows (`/mnt/c/work/app`) are read as
  `C:\work\app`.

## What was checked, and how

A stand-in session (a Node program that registers itself in
`~/.claude*/sessions` like Claude Code does, asks for bracketed paste and logs
every byte it gets) ran in each terminal, so a reply's exact bytes could be
compared without spending tokens.

- Mac, through the installed app's island (Accessibility presses, nothing
  typed by hand): Reply to iTerm2 3.7.6, Ghostty 1.4.0, tmux 3.8 inside
  Terminal, WezTerm and kitty 0.49.2 arrived as `ESC[200~text ESC[201~` then
  `\r`. Open picked the session's tab over another session's in iTerm2,
  Ghostty, WezTerm and kitty, and the tmux window and the Terminal tab
  attached to it in tmux. A kitty without remote control shows "Turn on
  remote control in kitty.conf to reply".
- Mac, the extension: Install in Settings put it into VS Code 1.144, and the
  app updated it in VS Code and Antigravity by itself when its version rose.
  VS Code's extension host answers the bridge's ping. A reply into a real VS
  Code terminal was not run.
- Windows 11 ARM64 VM, WezTerm 20240203 (x64, software WebGPU): the live test
  `hosts::tests::live_session_reply_reaches_its_host` found pane 0 from the
  stand-in's environment, the reply arrived with its line break and quotes,
  and Open switched to that pane's tab from another. Git Bash was checked in
  the browser build of the island only.
- JetBrains (#329), without a JetBrains IDE running: the IDEs' first start
  asks to accept the JetBrains User Agreement, which is the person's to
  accept. A stand-in IDE ran the plugin's own server and protocol classes
  with "tabs" that are stand-in sessions on a pty each, written to the way
  the plugin writes to a pty. On the Mac it was an app with a
  `product-info.json`, started through LaunchServices from a VS Code
  terminal (so its sessions inherited `TERM_PROGRAM=vscode`); the island's
  own code (a probe built from the app's sources, and the menu bar panel of
  an isolated test copy) named the IDE, found its process and socket, typed a
  two-line reply as one bracketed paste and a return, pressed keys, and Open
  selected the right one of three tabs. With the socket gone the reply field
  asked for the bridge, and Open gave the IDE the project Claude Code's lock
  file lists. Settings listed the real IntelliJ IDEA, PyCharm and WebStorm
  2026.3 installs and put the plugin into and out of PyCharm's plugins
  folder. On Linux (the arm64 VM) the stand-in ran as `bin/pycharm` of an IDE
  folder, like the native launcher; `hosts::locate` named it PyCharm, Open
  and a reply with the registration's key reached the right one of two tabs.
  The plugin's tests run with JDK 17 on the Mac and Linux.
- JetBrains (#329) in real IDEs on the Mac: IntelliJ IDEA 2026.3 with two
  projects (three terminal tabs in one, one in the other) and PyCharm 2026.3
  with a third, stand-in sessions in the tabs. Settings installed the plugin
  into IntelliJ IDEA, PyCharm and WebStorm, updated WebStorm's outdated copy
  and removed it again; after a restart IntelliJ IDEA and PyCharm logged the
  plugin listening. Open (from the menu bar panel and from a probe) raised
  the right project window, across the two IDEs too, and selected the right
  tab, in the reworked terminal and, after switching IntelliJ IDEA to the
  classic one, there too; `shown` said yes for that tab only, and no while
  another app was in front. Replies reached a tab that wasn't selected, as
  one bracketed paste and a return, and keys arrived. Without the plugin the
  reply field asked for it and Open raised the window by its title, or gave
  the IDE the folder from Claude Code's lock file. That run found two bugs,
  both fixed: `open -a <IDE> <folder>` doesn't bring an open project
  forward (the IDE's launcher does), and the "Restart to load it" note
  stayed after the restart.

- Herdr (#328), 0.9.5 from Homebrew on the Mac and the release binary on
  Linux (arm64 VM, Xvfb with xfwm4, kitty), with stand-in sessions in three
  panes of one Herdr session: one beside a shell, one in a second tab and one
  in a second workspace. On the Mac, through an isolated test copy's island
  (Accessibility presses): each row carried a "Herdr" chip and "Open in Herdr
  in Terminal"; Open from another app switched Herdr to the session's
  workspace, tab and pane and brought the Terminal window of the Herdr client
  used last forward; a two-line reply reached its pane only, as one
  bracketed paste and a return, while Herdr's focus stayed on another pane.
  A probe built from the app's sources said "shown" for the focused pane
  with its Terminal window in front, and "hidden" for the other panes, with
  another app in front, and with another Terminal window in front. The
  waiting sound stayed quiet for the focused pane and played for another.
  With the client closed, Open said "Herdr · detached" and Attach opened
  `herdr session attach <name>` in a new Terminal window. On Linux the live
  test `hosts::tests::live_session_reply_reaches_its_host` did the same
  (Open from another window raised kitty on the right pane, a reply reached
  only that pane, `shown` true and false as above, `herdr session attach`
  for a session with no client). Nested both ways on the Mac and on Linux: a
  session in tmux or zellij run in a Herdr pane is tmux's or zellij's, and
  Open brings Herdr's pane forward around it; a session in Herdr run in a
  tmux pane is Herdr's, and Open selects the tmux pane too. On Windows 11
  ARM64 (the VM, Herdr's x64 build under emulation, its client in Windows
  Terminal) the app found the three panes, Open raised Windows Terminal
  over Notepad on the right workspace, a reply reached only its pane,
  `sessions_terminal_shown` was true only for the focused pane with Windows
  Terminal in front, and with the client closed Open offered Attach, which
  opened `herdr session attach work` in a new Windows Terminal window.

## Questions the issue asked first

- **tmux.** Reproduced before the change: a process in a tmux pane started
  from Terminal inherits `__CFBundleIdentifier=com.apple.Terminal` and has the
  pane's device (`/dev/ttys029`), which no Terminal tab has. It was classified
  as a Terminal tab, so Reply failed and Open only raised Terminal. tmux sets
  `TMUX`, `TMUX_PANE` and `TERM_PROGRAM=tmux` in every pane.
- **Ghostty.** Ghostty 1.3 added AppleScript; 1.4 gives each terminal a `tty`
  and a `pid`, which is what makes a safe match possible. On 1.3 asking for
  `tty` fails and the session counts as not found: Ghostty comes forward and
  nothing is typed.
- **Warp.** No scripting that types into a tab; since May 2026 each pane's
  environment names it with a focus link, which brings it forward, and a
  mark in the title proves it has the keyboard before a paste
  ([above](#warp-325)).
- **WSL on Windows.** Sessions in a distribution added in Settings are
  reached ([wsl.md](wsl.md)): replies go into tmux there, or into the plain
  tab whose title takes a mark put on the session's terminal for a moment.
  The editors' own terminals on WSL aren't typed into yet, and neither is
  zellij inside WSL; zellij run natively on Windows (0.44 and later) is
  reached as above.
- **The VS Code Claude Code panel** (the extension's own chat, not the
  terminal) has no terminal to type into. It is left for a separate issue.

## Not done

- tmux on Windows outside WSL.
- zellij on remote hosts: remote sessions are reached through tmux only.
- Herdr on remote hosts (`herdr --remote`, saved machines): a session there
  is reached like any other remote one.
- Typing into one tab of mintty: it offers no way that targets one tab
  safely. Warp from before May 2026 on the Mac or Linux, Warp on Wayland: [above](#what-warp-still-lacks).
  Alacritty on Wayland: [above](#what-alacritty-still-lacks).
- JetBrains on Windows and Linux with real IDEs (stand-ins and unit tests
  only), and WebStorm with the plugin loaded (its first start waited on
  macOS's "downloaded from the internet" prompt).
- IntelliJ IDEA 2026.3 warns "Cannot update plugin: unable to identify where
  Openbar Terminal Bridge was installed from" for any plugin put in its
  plugins folder rather than installed from a repository. Openbar keeps the
  plugin up to date itself; the warning would go if the plugin were on
  JetBrains Marketplace. Claiming Marketplace as its source without being
  there would let whoever takes the plugin's id there update it.
- The name "tmux in Ghostty" is worked out when the island first sees the
  session; a tmux attached to another terminal later keeps the old name until
  the session restarts. Open always looks again.
