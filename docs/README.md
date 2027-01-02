# Openbar: features and guides

What Openbar does on each platform, with recordings, and the guides that go deeper. To install it, see the [README](../README.md#install).

<p align="center">
  <img src="assets/readme/sessions/demo.gif" width="820" alt="Five Claude Code sessions in the island: a permission allowed, a question answered, a reply sent, a conversation enlarged, subagents at work and a Clawd dressed up">
</p>

## Sessions

Every agent session on your machine, in one list. When one needs you, the island opens with the request in full.

<table>
  <tr>
    <td width="50%"><img src="assets/readme/sessions/allow.gif" alt="A permission request opens in the island and is allowed with one click"></td>
    <td width="50%"><img src="assets/readme/sessions/answer.gif" alt="A question from Claude answered by picking an option in the island"></td>
  </tr>
  <tr>
    <td><b>Allow</b><br>Allow, Deny or Always, with the whole command or the file diff in view, and more of the file a click away. <kbd>⌘Y</kbd> <kbd>⌘N</kbd> <kbd>⌘T</kbd> work from any app.</td>
    <td><b>Answer</b><br>Pick one option, several, or write your own.</td>
  </tr>
  <tr>
    <td><img src="assets/readme/sessions/reply.gif" alt="A reply typed in the island arriving in the session's terminal"></td>
    <td><img src="assets/readme/sessions/watch.gif" alt="A session's page enlarged to read the conversation as it grows"></td>
  </tr>
  <tr>
    <td><b>Reply</b><br>Type or speak in the island and it lands in the session's own terminal or editor. Images too. Speech is recognized on your machine.</td>
    <td><b>Watch</b><br>Enlarge a session to read the conversation live, with tools, tasks, cost and model.</td>
  </tr>
  <tr>
    <td><img src="assets/readme/sessions/subagents.gif" alt="Three subagents listed under the session that started them"></td>
    <td><img src="assets/readme/sessions/wardrobe.gif" alt="The wardrobe changing a Clawd's shell color, hat and glasses"></td>
  </tr>
  <tr>
    <td><b>Subagents</b><br>Agents a session starts get rows of their own, background ones included.</td>
    <td><b>A Clawd each</b><br>Every session gets a pixel buddy in a random costume. Dress it up.</td>
  </tr>
</table>

| Agent | In the list | Approve in the island | Reply from the island |
|---|:-:|:-:|:-:|
| Claude Code | ✓ | ✓ | ✓ |
| Codex | ✓ | ✓ | ✓ |
| OpenCode | ✓ | ✓ | ✓ |
| Gemini CLI | ✓ | ✓ where its terminal takes keys (0.66 or later); in Gemini CLI otherwise | ✓ |
| Copilot CLI | ✓ | ✓ where its terminal takes keys (1.0.105 or later); in Copilot CLI otherwise | ✓ |
| Cursor | ✓ | in Cursor | `cursor-agent` only |
| Pi | ✓ | asks none | ✓ |
| Mistral Vibe | ✓ | ✓ from New session; in Mistral Vibe otherwise | ✓ |
| Devin CLI | ✓ | in Devin CLI | ✓ |
| Google Antigravity | ✓ | in Antigravity | `agy` only |
| Grok CLI | ✓ | ✓ where its terminal takes keys; in Grok CLI otherwise | ✓ |
| ZCode | ✓ | ✓, questions too | `zcode` in a terminal only |
| Hermes | ✓ | ✓, questions too | in a terminal only |
| Qwen Code | ✓ | ✓, questions and plans too | ✓ |
| Factory Droid | ✓ | ✓ where its terminal takes keys, questions and specs too | ✓ |
| Cline | ✓ | ✓ for the CLI, by keys or through Cline's hub; in Cline's panel for the extension | ✓ for the CLI |
| Kimi Code | ✓ | ✓ by keys in its terminal, through its own server for `kimi web` and the Kimi Code app; in its panel for VS Code | ✓ except in VS Code |
| Kiro CLI | ✓ | ✓ | ✓ |
| OpenClaw | ✓ | ✓ once its exec approvals are on | ✓ |
| Goose | ✓ | ✓ for the CLI, by keys in its terminal; in the app or editor for theirs | ✓ for the CLI |
| Aider | ✓ | ✓ where the island reads its terminal's screen; in Aider otherwise | ✓ |
| Amp | ✓ | in Amp, which asks nothing by default; the row says so and Open takes you there | ✓ |
| DeepSeek Harness | ✓ | ✓ approvals and questions, racing its own Web UI | ✓ |
| CodeBuddy | ✓ | ✓ for `codebuddy`, questions and plans too; in the IDE for its sessions | ✓ for `codebuddy` |
| Command Code | ✓ | ✓ approvals and questions; a plan in Command Code | ✓ |
| MiniMax Code CLI | ✓ | ✓, questions and plans too, by keys once its eight seconds pass | ✓ |
| MiMo Code | ✓ | ✓ permissions and questions, racing MiMo's own dialog | ✓ |
| Oh My Pi | ✓ | ✓ approvals, plans and questions, racing its own dialog | ✓ |
| Qoder | ✓ | ✓ for `qodercli`: approvals, Always, questions and plans; in the IDE for its sessions | ✓ for `qodercli` |
| Kilo Code | ✓ | ✓ permissions, questions and plans, racing Kilo's own dialog, in the terminal, in VS Code and in Kilo Desktop | ✓ |
| Trae (TRAE IDE with SOLO, TRAE CLI) | ✓ | ✓ for `traecli`: approvals; its questions and plans, and the IDE's asks, in Trae | ✓ for `traecli` |

Background sessions (`claude --bg`), plan limits and **New session** are there too. When you start a session in a folder another agent is working in, it gets [its own git worktree](session-worktrees.md), with your `.env` copied in and your setup command run if you want, so the two don't change each other's files. Sessions on [machines you reach over SSH](remote-hosts.md) and [in Docker containers and devcontainers](containers.md) can show up too, with the host's or the container's name on them, and so can sessions [in WSL](wsl.md) on Windows. See [what each agent allows](more-session-agents.md) and [which terminals replies reach](terminal-hosts.md). Scripts and agents without an integration can post notices and ask yes/no questions in the island with [`openbar notify`, `openbar ask` and `openbar mcp`](island-protocol.md).

## More tools on the Mac

Openbar grew out of a full menu bar toolkit, and all of it is still here. Install only the features you use.

<table>
  <tr>
    <td width="50%"><img src="assets/readme/window-switcher.gif" alt="Switching between windows with live previews"></td>
    <td width="50%"><img src="assets/readme/shelf-demonstration.gif" alt="Files dropped on the shelf and dragged out again"></td>
  </tr>
  <tr>
    <td><b>App switcher</b><br>Windows, not just apps, with live previews.</td>
    <td><b>Shelf</b><br>Park files on the way from one app to another.</td>
  </tr>
  <tr>
    <td><img src="assets/readme/cut-and-paste.gif" alt="A folder cut with Command-X and pasted with Command-V in Finder"></td>
    <td><img src="assets/readme/quit-on-close.gif" alt="Closing an app's last window quits the app"></td>
  </tr>
  <tr>
    <td><b>Cut and paste</b><br><kbd>⌘X</kbd> and <kbd>⌘V</kbd> move files in Finder.</td>
    <td><b>Quit on close</b><br>Closing the last window quits the app.</td>
  </tr>
</table>

A volume mixer, a system monitor, clipboard history, window layouts, keep awake, Now Playing, a timer, a calendar, downloads and more are each one switch away in the Features hub.

From 1 December to 7 January it also snows in the island. Push the drifts with the pointer, or press an empty spot and drag to roll a snowball for the snowman, who puts on more clothes with every turn your agents finish. **Settings › Holidays** turns it off, or keeps it on after the season.

## On Windows 11

The same app, built with Tauri, sits in the Windows 11 taskbar or on an edge of the screen. It has its own installer for x64 and arm64.

<p align="center">
  <img src="../windows/docs/assets/readme/sessions.gif" width="820" alt="The Windows island: the Sessions list, a permission allowed, the session back at work, and a question answered">
</p>

<table>
  <tr>
    <td width="50%"><img src="../windows/docs/assets/readme/music.gif" alt="The island opening on Now Playing with the song, progress and playback controls"></td>
    <td width="50%"><img src="../windows/docs/assets/readme/controls.gif" alt="The Controls page, then the volume mixer with an app's level dragged down and up"></td>
  </tr>
  <tr>
    <td><b>Now Playing</b><br>Spotify, a browser or Media Player, with synced lyrics and what's up next.</td>
    <td><b>Controls and mixer</b><br>Volume, outputs and a level for every app playing sound.</td>
  </tr>
  <tr>
    <td><img src="../windows/docs/assets/readme/system.gif" alt="System cards for processor, graphics, memory, battery, network, disk and power updating live"></td>
    <td><img src="../windows/docs/assets/readme/clipboard.gif" alt="Clipboard history, then files kept on the island's shelf"></td>
  </tr>
  <tr>
    <td><b>System</b><br>Processor, memory, battery, network and disk, live, with history a click away.</td>
    <td><b>Clipboard and Files</b><br>A searchable clipboard history and a shelf for files on the move.</td>
  </tr>
</table>

<p align="center"><sub>Recorded from the Windows island's own interface with sample data.</sub></p>

[Download the installer](https://github.com/wrr-studio/OpenBar/releases?q=windows&expanded=true) or [read the Windows notes](../windows/README.md) for timers, calendar, downloads, screen capture, Watch and the rest.

## Build the Mac app from source

You need Apple Silicon, macOS 14 or later and the Xcode Command Line Tools.

```sh
git clone https://github.com/wrr-studio/OpenBar.git
cd Openbar
./build.sh --dev --install
```

Then turn on Sessions as the [README](../README.md#install) describes.

> [!NOTE]
> This builds **Openbar (Developer)**. It has its own bundle ID, so it can sit beside an installed Openbar, but run only one of them at a time or you get two islands.

[CONTRIBUTING.md](../CONTRIBUTING.md) covers the tests, the layout and the checks every pull request runs.

## Private by default

> [!IMPORTANT]
> Prompts, replies and commands never leave your machine, unless you set up [notifications away from the computer](away-notifications.md), which are off until you do. They stay hidden until you turn on **Show previews**, and even then they're kept in memory only. Openbar sends one anonymous usage ping a day, which you can switch off. With the app closed, your agents ask in the terminal as usual. See [everything the app reads and writes](PRIVACY.md).

## Guides

| Guide | What it covers |
|---|---|
| [Privacy](PRIVACY.md) | What is read, what is kept, what the daily ping sends |
| [Permissions](PERMISSIONS.md) | Every macOS permission, in plain words |
| [Troubleshooting](TROUBLESHOOTING.md) | The common fixes |
| [Claude Code sessions](claude-sessions-spike.md) | What Claude Code exposes and how the island uses it |
| [Codex sessions](codex-sessions.md) | How the island talks to Codex's app server |
| [More agents](more-session-agents.md) | Gemini CLI, Copilot CLI, OpenCode, Cursor, Pi, Mistral Vibe, Devin CLI, Google Antigravity, Grok CLI, ZCode, Hermes, Qwen Code, Factory Droid, Cline, Kimi Code, Kiro CLI, OpenClaw, Goose, Aider, Amp, DeepSeek Harness, CodeBuddy, Command Code, MiniMax Code CLI, MiMo Code, Oh My Pi, Qoder, Kilo Code and Trae |
| [Background sessions](background-sessions.md) | `claude --bg`, Agent View and New session |
| [Session worktrees](session-worktrees.md) | When a new session gets its own git worktree, and what is set up in it |
| [Handoff](session-handoff.md) | What a turn changed, checked and left open, and Done · N open |
| [Pictures](session-pictures.md) | A screenshot sent to a session with your marks on it, and the pictures an agent made on its page |
| [One sentence](session-sentence.md) | What a finished turn did and what it asks, where the sentence comes from, and which agents can be asked for it |
| [Terminals](terminal-hosts.md) | Every terminal and editor replies reach |
| [Remote hosts](remote-hosts.md) | Sessions on machines reached over SSH |
| [Containers](containers.md) | Sessions in Docker containers and devcontainers |
| [WSL](wsl.md) | Sessions in WSL distributions on Windows |
| [Notices and questions](island-protocol.md) | `openbar notify`, `openbar ask`, `openbar mcp`, and the protocol for scripts and agents of your own |
| [Notifications away from the computer](away-notifications.md) | Requests, a thread per session that reads like a chat (or a live card), prompts and voice notes, `/stop`, new sessions, a session's model and mode, `/compact`, `/usage` and `/resume` from a Telegram or Discord bot, pictures both ways, files and `/diff` from the agent's work, and `/screen` |
| [Windows](../windows/README.md) | The Windows island, installer and build |
| [Linux](../windows/docs/linux.md) | The island under X11 and Wayland: the build and what works |
