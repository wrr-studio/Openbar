<p align="center"><img src="https://raw.githubusercontent.com/wrr-studio/OpenBar/bb7d5b691299a35f454af53ec0c4a18a2b3c00da/docs/assets/releases/openbar-3.19.gif" width="860" alt="Openbar 3.19, the holiday edition: snow to sweep off your sessions, a snowball that knocks the snowman over, lights that turn amber when an agent waits and green when it finishes, and fireworks for the New Year"></p>

## Download

If you have 1.0.0 or later, Openbar offers this update by itself. Otherwise download the installer for your PC:

| Your PC | Installer |
|---|---|
| Intel or AMD (most PCs) | **Openbar_1.16.0_x64-setup.exe** |
| Snapdragon or other ARM | **Openbar_1.16.0_arm64-setup.exe** |

The installer isn't signed yet, so Windows may say **Windows protected your PC**. Choose **More info**, then **Run anyway**. It installs over any earlier version and keeps your settings and hooks.

## New since 1.15.0

- **Holiday edition.** From 1 December to 7 January it snows in the open island. The snow settles on your sessions. Push it off with the pointer, or press an empty spot and drag to roll a snowball for the snowman. Every turn your agents finish that day dresses him: arms, buttons, a scarf and a hat, then a tree, its lights and a present. The fairy lights along the island turn amber when a session waits and sweep green when one finishes. Sessions, the Companion and the Openbar icon wear winter outfits, a sleigh flies past now and then, and on New Year's Eve the island counts down and sets off fireworks. **Settings › Holidays** turns off any part of it, and **Hide Holiday Look** in the island's right-click menu turns off all of it.
- **Finish the work from the island.** When a session leaves changes behind, a strip on its page takes them one step at a time from uncommitted files to a merged pull request: the commit, a draft pull request through your own `gh`, its checks, and the clean-up of the worktree once you have merged. When a check fails you can read its log, and **Let Claude fix it** sends it to the session. The same steps come to the session's thread in Telegram and Discord. Nothing is committed, pushed or deleted without a click.
- **Discord replies arrive.** Reply on a Discord notification now sends your words to the conversation it came from. Openbar switches Discord to the right channel, thread or direct message, checks it and then sends; when it can't tell for sure, it sends nothing and keeps your draft. On the Notifications page the reply field grows with what you write.
- **More of Grok.** The island answers Grok CLI's questions and shows its to-do list and effort, and Grok sessions are in Recent, with Resume and Fork, and in New session. The AI Agents page shows what is left to spend: a SuperGrok plan's credit and its pay as you go limit, and with a management key your xAI team's balance too.
- **Requests find you.** A permission request or a question that comes while you work in another app shows a notice over it, on whichever desktop you are. One that comes behind the lock screen or a full-screen app waits and shows once the island can.
- **Settings for agents.** Sessions, Approvals, Phone and Hooks have a page each, in a new **Agents** group. Every option is still there, set the way you left it.
- **Side notices and Edge Light.** On a left or right edge a notice is now a slim column, so a long message no longer covers part of the screen; the wider card is still a choice in **Settings › Layout**. The section gallery's Glass Icons tiles are now **Edge Light**: bare icons under a thin rim that lights up near the pointer.
- **Wardrobe.** 28 more things for sessions to wear, from a pirate hat and heart glasses to reindeer antlers and a cup of cocoa.
- **Openbar in Polish.** Pick **Polski** in **Settings › General › Language**. With the language on automatic, a Windows set to Polish gets it by itself.
- **Fixes.** A new session can start from the phone with a picture. The number on a usage card is now the limit that runs out first. A waiting session shows once, in the queue or in the list. A Cowork request that Claude Desktop withdrew no longer keeps waiting. A session started from the phone can still be reached after Openbar restarts. Always proceed and the Allow rules answer agents other than Claude Code and Codex too. A finished turn shows its notice while another app is in front. The notch on the bottom edge is as big as at the top. The gallery's tiles are sharp at 125% and other scales. The first run shows every agent it finds, where it knew six. The island no longer redraws its page halfway through opening.

The full list is in the [CHANGELOG](https://github.com/wrr-studio/OpenBar/blob/v3.19.0/CHANGELOG.md).
