<p align="center"><img src="https://raw.githubusercontent.com/wrr-studio/OpenBar/bb7d5b691299a35f454af53ec0c4a18a2b3c00da/docs/assets/releases/openbar-3.19.gif" width="860" alt="Openbar 3.19, the holiday edition: snow to sweep off your sessions, a snowball that knocks the snowman over, lights that turn amber when an agent waits and green when it finishes, and fireworks for the New Year"></p>

## Download

| Your system | Package |
|---|---|
| Debian, Ubuntu, Mint | **Openbar_1.14.0_amd64.deb**, on Arm `Openbar_1.14.0_arm64.deb` |
| Fedora, openSUSE | **Openbar-1.14.0-1.x86_64.rpm**, on Arm `Openbar-1.14.0-1.aarch64.rpm` |
| Anything else | **Openbar_1.14.0_amd64.AppImage**, on Arm `Openbar_1.14.0_aarch64.AppImage` |

```sh
sudo apt install ./Openbar_1.14.0_amd64.deb
sudo dnf install ./Openbar-1.14.0-1.x86_64.rpm
chmod +x Openbar_1.14.0_amd64.AppImage && ./Openbar_1.14.0_amd64.AppImage
```

Built on Ubuntu 22.04, needs glibc 2.35 or later. Install over 1.13.0; your settings stay.

## New since 1.13.0

- **Holiday edition.** From 1 December to 7 January it snows in the open island. The snow settles on your sessions. Push it off with the pointer, or press an empty spot and drag to roll a snowball for the snowman. Every turn your agents finish that day dresses him: arms, buttons, a scarf and a hat, then a tree, its lights and a present. The fairy lights along the island turn amber when a session waits and sweep green when one finishes. Sessions, the Companion and the Openbar icon wear winter outfits, a sleigh flies past now and then, and on New Year's Eve the island counts down and sets off fireworks. **Settings › Holidays** turns off any part of it, and **Hide Holiday Look** in the island's right-click menu turns off all of it.
- **Finish the work from the island.** When a session leaves changes behind, a strip on its page takes them one step at a time from uncommitted files to a merged pull request: the commit, a draft pull request through your own `gh`, its checks, and the clean-up of the worktree once you have merged. When a check fails you can read its log, and **Let Claude fix it** sends it to the session. The same steps come to the session's thread in Telegram and Discord. Nothing is committed, pushed or deleted without a click.
- **Replies in more terminals.** Reply, Stop, Compact and Open now reach sessions in GNOME Terminal, Konsole, Xfce Terminal and Ghostty on X11, with several windows and tabs open. When Openbar can't tell the session's tab for sure, it types nothing and says why. Wayland isn't covered yet.
- **A smoother island.** On an Intel HD 520 laptop nearly every opening dropped frames; now 2 in 30 do. With long sessions open, Openbar at rest uses about a third less CPU.
- **More of Grok.** The island answers Grok CLI's questions and shows its to-do list and effort, and Grok sessions are in Recent, with Resume and Fork, and in New session. The AI Agents page shows what is left to spend: a SuperGrok plan's credit and its pay as you go limit, and with a management key your xAI team's balance too.
- **Requests find you.** A permission request or a question that comes while you work in another app shows a notice over it, on whichever desktop you are. One that comes behind the lock screen or a full-screen app waits and shows once the island can.
- **Settings for agents.** Sessions, Approvals, Phone and Hooks have a page each, in a new **Agents** group. Every option is still there, set the way you left it.
- **Side notices and Edge Light.** On a left or right edge a notice is now a slim column, so a long message no longer covers part of the screen; the wider card is still a choice in **Settings › Layout**. The section gallery's Glass Icons tiles are now **Edge Light**: bare icons under a thin rim that lights up near the pointer.
- **Wardrobe.** 28 more things for sessions to wear, from a pirate hat and heart glasses to reindeer antlers and a cup of cocoa.
- **Openbar in Polish.** Pick **Polski** in **Settings › General › Language**. With the language on automatic, a system set to Polish gets it by itself.
- **Fixes.** The AppImage's island shows on X11, where on some computers nothing was drawn. The open island no longer stays black on an X server without DRI3, such as a VM without 3D. An island on a side edge keeps its rounded corners. `pactl` ends together with Openbar. The welcome window draws a Linux panel instead of the Windows taskbar, and the first run shows every agent it finds, where it knew six. Openbar finds the Antigravity app its .deb installs. A new session can start from the phone with a picture. The number on a usage card is now the limit that runs out first. A waiting session shows once, in the queue or in the list. A Cowork request that Claude Desktop withdrew no longer keeps waiting. Always proceed and the Allow rules answer agents other than Claude Code and Codex too. The notch on the bottom edge is as big as at the top.

The full list is in the [CHANGELOG](https://github.com/wrr-studio/OpenBar/blob/v3.19.0/CHANGELOG.md).
