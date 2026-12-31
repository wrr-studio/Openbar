<p align="center">
  <img src="docs/assets/brand/openbar-hero.gif" width="100%" alt="Openbar. Keep an eye on every coding agent. Three screens side by side with the same app: on Linux it opens from the side edge, on a Mac from the notch and on Windows from the taskbar, with little voxel agents in costumes above them">
</p>

https://github.com/user-attachments/assets/309d9aa6-f3ea-4d5f-a578-3115ea008ec3

<p align="center">
  Openbar keeps every session of Claude Code, Codex and 29 other coding agents in one list and shows which one needs you.<br>
  Put it in the notch, in the Windows taskbar or on the edge of any screen, and answer from there.
</p>

<p align="center">
  <a href="#install"><img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-1C1C1C?style=flat&labelColor=080808&logo=apple&logoColor=white"></a>
  <a href="windows/README.md"><img alt="Windows 11" src="https://img.shields.io/badge/Windows-11-1C1C1C?style=flat&labelColor=080808"></a>
  <a href="windows/docs/linux.md"><img alt="Linux under X11 and Wayland" src="https://img.shields.io/badge/Linux-X11%20%7C%20Wayland-1C1C1C?style=flat&labelColor=080808&logo=linux&logoColor=white"></a>
  <a href="LICENSE"><img alt="License GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-EDEDED?style=flat&labelColor=080808"></a>
</p>

<p align="center">
  <a href="#install"><img src="docs/assets/readme/download/mac.png" width="245" alt="Download for Mac, macOS 14 or later"></a>
  <a href="https://github.com/wrr-studio/OpenBar/releases?q=windows&expanded=true"><img src="docs/assets/readme/download/windows.png" width="277" alt="Download for Windows 11"></a>
  <a href="https://github.com/wrr-studio/OpenBar/releases?q=%22for+Linux%22&expanded=true"><img src="docs/assets/readme/download/linux.png" width="253" alt="Download for Linux: deb, rpm, AppImage"></a>
</p>

<p align="center">
  <a href="https://openbar.run">Website</a>
  &nbsp;&nbsp;&nbsp;
  <a href="docs/README.md">Features and guides</a>
  &nbsp;&nbsp;&nbsp;
  <a href="https://github.com/wrr-studio/OpenBar/discussions">Discussions</a>
</p>

<p align="center">
  <a href="https://x.com/_Openbar_"><img src="docs/assets/readme/social/x.png" width="226" alt="Follow @_Openbar_ on X"></a>
</p>

<p align="center">
  <img src="docs/assets/readme/agents/agents.png" width="100%" alt="31 agents share one list: Claude Code, Codex, OpenCode, Gemini CLI, Copilot CLI, Cursor, Pi, Mistral Vibe, Devin CLI, Google Antigravity, Grok CLI, ZCode, Hermes, Qwen Code, Factory Droid, Cline, Kimi Code, Kiro CLI, OpenClaw, Goose, Aider, Amp, DeepSeek Harness, CodeBuddy, Command Code, MiniMax Code CLI, MiMo Code, Oh My Pi, Qoder, Kilo Code and Trae">
</p>

<p align="center">
  <a href="docs/terminal-hosts.md"><img src="docs/assets/readme/terminals/terminals.png" width="100%" alt="Open lands in the right window: Open and Reply reach sessions in Terminal, iTerm2, Ghostty, WezTerm, kitty, Alacritty, cmux, Warp, Orca, Windows Terminal, tmux, zellij, Herdr, the terminals of VS Code, Cursor, Windsurf and JetBrains IDEs, and Docker containers"></a>
</p>

<p align="center">
  <img src="docs/assets/readme/openbar-demo.gif" width="100%" alt="The demo from openbar.run: Openbar lists every session, allows a command, approves a plan, sends a reply to the terminal, compacts a long conversation and starts a new agent">
</p>

## What Openbar does

- Permission requests, questions and plans open in the island with the full command or diff.
- A reply you type or speak lands in the session's own terminal or editor.
- Claude Code, Codex, OpenCode, Gemini CLI, Copilot CLI, Cursor, Pi, Mistral Vibe, Devin CLI, Google Antigravity, Grok CLI, ZCode, Hermes, Qwen Code, Factory Droid, Cline, Kimi Code, Kiro CLI, OpenClaw, Goose, Aider, Amp, DeepSeek Harness, CodeBuddy, Command Code, MiniMax Code CLI, MiMo Code, Oh My Pi, Qoder, Kilo Code and Trae share one list.
- Start a session in a folder another agent is working in, and it gets its own git worktree.
- Any script or agent can post a notice or ask a question in the island: `openbar notify "Deploy done"`, `if openbar ask "Ship it?"; then …`, or `openbar mcp` for MCP clients ([how](docs/island-protocol.md)).
- Prompts, replies and files stay on your machine, unless you turn on notifications away from the computer (Telegram and Discord). Openbar sends one anonymous usage ping a day, which you can switch off ([privacy](docs/PRIVACY.md)).
- A menu bar toolkit comes with it: a volume mixer, a system monitor, clipboard history and more.

## On your phone

<p align="center">
  <img src="docs/assets/readme/openbar-phone.gif" width="100%" alt="Your agents, from your phone. Telegram on one phone and Discord on another, with a thread per session: a command is allowed, a question answered and a reply typed on the phone lands in the session on the MacBook in the middle">
</p>

Step away from the computer and your sessions follow you to Telegram or Discord, through a bot you make yourself. Every session gets its own thread that reads like a chat with the agent. From there you can allow a command or answer a question with the island's buttons, type or record a reply, or start a new session and pick its model. It stays off until you set it up, and works the same on Mac, Windows and Linux. The guide with pictures is at [openbar.run/phone](https://openbar.run/phone), and the details are in [docs/away-notifications.md](docs/away-notifications.md).

## Install

**Mac** (Apple Silicon, macOS 14 or later), with Homebrew:

```sh
brew tap wrr-studio/openbar
brew trust wrr-studio/openbar
brew install --cask wrr-studio/openbar/openbar
```

Or with one line in Terminal:

```sh
curl -fsSL https://openbar.run/install.sh | sh
```

Openbar isn't notarized yet; installed either of these ways, it opens without macOS's warning. The line runs [Tools/install.sh](Tools/install.sh), which checks the download's signature before it puts Openbar in Applications; run it again to update.

Or get the DMG from the [latest Mac release](https://github.com/wrr-studio/OpenBar/releases?q=Mac&expanded=true) and drag Openbar to Applications. The first time, a DMG from the browser needs Open Anyway: choose **Done**, then **Open Anyway** in System Settings › Privacy & Security, and again to confirm.

<p align="center"><img src="docs/assets/readme/open-anyway.gif" width="560" alt="macOS says Openbar was not opened; in System Settings, Privacy and Security, Open Anyway opens it"></p>

**Windows 11**, with winget:

```powershell
winget install MFDEV.Openbar
```

Or run the installer from the [latest Windows release](https://github.com/wrr-studio/OpenBar/releases?q=windows&expanded=true).

On the Mac and on Windows, Openbar then updates itself: it checks once a day and asks before installing. `brew upgrade` and `winget upgrade` work too.

**Linux** (X11): get the `.deb`, `.rpm` or AppImage from the [latest Linux release](https://github.com/wrr-studio/OpenBar/releases?q=%22for+Linux%22&expanded=true), for x86_64 or Arm64. On Wayland the island works on compositors with layer-shell and on GNOME through XWayland, with some features still X11 only; see the [Linux notes](windows/docs/linux.md).

On the Mac, turn sessions on in Openbar's Settings: install **AI Agents** in the Features hub, turn on **Sessions** under Dynamic Island, then go to **Hooks** and choose **Install** under Claude Code. Then start `claude` or `codex`.

## Docs

[Features and guides](docs/README.md) · [Privacy](docs/PRIVACY.md) · [Permissions](docs/PERMISSIONS.md) · [Troubleshooting](docs/TROUBLESHOOTING.md) · [Windows](windows/README.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Code of conduct](CODE_OF_CONDUCT.md)

## License

[GPL 3.0 or later](LICENSE). Openbar is built on [Vorssaint](https://github.com/vorssaint/vorssaint-utils), copyright 2026 Vorssaint; the changes in this repository are copyright 2026 MF DEV, Adrian (@atekuu) and the Openbar contributors, under the same license. Openbar is not affiliated with Vorssaint; see [TRADEMARKS.md](TRADEMARKS.md).

## Contributors

<div align="center">
  <table>
    <tr>
      <td align="center" width="150"><a href="https://github.com/MF-DEEV"><img src="https://github.com/MF-DEEV.png?size=160" width="72" height="72" alt=""><br><b>MF DEV</b></a></td>
      <td align="center" width="150"><a href="https://github.com/atekuu"><img src="https://github.com/atekuu.png?size=160" width="72" height="72" alt=""><br><b>Adrian</b></a></td>
      <td align="center" width="150"><a href="https://github.com/Dotims"><img src="https://github.com/Dotims.png?size=160" width="72" height="72" alt=""><br><b>Dotims</b></a></td>
    </tr>
  </table>
</div>
