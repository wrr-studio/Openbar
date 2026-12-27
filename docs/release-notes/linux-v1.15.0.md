<p align="center"><img src="https://raw.githubusercontent.com/wrr-studio/OpenBar/0bace54369c8398e793003dfc70dc569bd27cc52/docs/assets/releases/openbar-3.20.gif" width="860" alt="Openbar 3.20: one sentence when a turn ends, a screenshot sent to a session, the agent's pictures with before next to after, worktrees set up before the agent starts, Kilo Desktop and Orca's chats among your sessions, and a Discord message answered on the island"></p>

## Download

| Your system | Package |
|---|---|
| Debian, Ubuntu, Mint | **Openbar_1.15.0_amd64.deb**, on Arm `Openbar_1.15.0_arm64.deb` |
| Fedora, openSUSE | **Openbar-1.15.0-1.x86_64.rpm**, on Arm `Openbar-1.15.0-1.aarch64.rpm` |
| Anything else | **Openbar_1.15.0_amd64.AppImage**, on Arm `Openbar_1.15.0_aarch64.AppImage` |

```sh
sudo apt install ./Openbar_1.15.0_amd64.deb
sudo dnf install ./Openbar-1.15.0-1.x86_64.rpm
chmod +x Openbar_1.15.0_amd64.AppImage && ./Openbar_1.15.0_amd64.AppImage
```

Built on Ubuntu 22.04, needs glibc 2.35 or later. Install over 1.14.0; your settings stay.

## New since 1.14.0

- **One sentence per turn.** When a session's turn ends, Openbar says what it did and what it wants from you, in its row, its notice and on its page. A turn that ends on a question says **Has a question** instead of **Done**. The sentence is taken from the agent's own reply, on your computer, and **Settings › Sessions › Short summary** turns it off or asks the agent to write it.
- **Send a screenshot to a session.** **Send to session** is the first button on a screenshot's preview, with the likeliest session already picked. Add a few words or speak them, take up to five screenshots, and press Enter. Draw on the picture first with a pen, an arrow, a box or numbers.
- **The agent's pictures.** Pictures a turn made show on the session's page. Open one large, slide between before and after, or press **Reply about this**.
- **Worktrees, set up.** A new worktree can get your ignored files, such as `.env`, and run a command such as `npm ci` before the agent starts. Both are under **Options** in New session. Openbar never runs a command you didn't pick.
- **Discord on hover.** Point at a Discord notification and the island opens with the whole message and a field to answer in. Sending from it needs X11, that conversation open in Discord, and Discord started with `--force-renderer-accessibility` or your desktop's accessibility turned on.
- **Kilo Desktop.** Its sessions are in the list. You answer its permissions, questions and plans on the island, and reply from there or from your phone. Restart Kilo Desktop once after the update.
- **Orca's agent chats.** Sessions in Orca's chat tabs, bots included, open from the island and take replies, with pictures.
- **More editors and terminals.** Reply and Open work in Antigravity IDE and Devin, with their editor extension installed under **Settings › Sessions** (Devin is listed as Windsurf). Open brings QTerminal, Terminator, MATE Terminal, LXTerminal, GNOME Console and XTerm forward.
- **Fixes.** Openbar no longer closes by itself after a song with a cover from the web starts. Ctrl+Alt+Space pressed just as a session asks for permission no longer stops it on X11. Screenshots start on Ubuntu 24.04 with X11, and on GNOME with Wayland they go through the desktop's own permission. Ctrl+V puts a picture into the reply box. A Codex session with a very long history no longer makes Openbar reconnect without end. A picture in a reply reaches every agent, where only Claude Code and Codex got it. Kilo Code no longer downloads 62 MB before its first session. The round buttons beside the island are whole while it closes, and what the closed island shows stays still under the pointer. Notices are no longer shortened where they have room, or cut while the island changes size.

The full list is in the [CHANGELOG](https://github.com/wrr-studio/OpenBar/blob/v3.20.0/CHANGELOG.md).
