<p align="center"><img src="https://raw.githubusercontent.com/wrr-studio/OpenBar/88d88b05eb405d1d91b9e2fa656b5c33c2e494d5/docs/assets/releases/openbar-3.21.gif" width="860" alt="Openbar 3.21, Happy New Year 2027: agents dance on a rooftop stage among fireworks, lasers, confetti and champagne. On the screen behind them two agents who tore at one folder each get their own, replies fly from Openbar into every terminal on Linux, and Allow for git push stays locked when the prompt says git push --force. Then: thank you, we love you all, lots more in 2027"></p>

## Download

If you have 1.0.0 or later, Openbar offers this update by itself. Otherwise download the installer for your PC:

| Your PC | Installer |
|---|---|
| Intel or AMD (most PCs) | **Openbar_1.18.0_x64-setup.exe** |
| Snapdragon or other ARM | **Openbar_1.18.0_arm64-setup.exe** |

The installer isn't signed yet, so Windows may say **Windows protected your PC**. Choose **More info**, then **Run anyway**. It installs over any earlier version and keeps your settings and hooks.

## New since 1.17.0

- **Agents keep out of each other's way.** Openbar now decides by itself whether a new session needs its own git worktree, so the **Own worktree** switch is gone. A session starts in the folder you picked, and gets a worktree only while another agent uses that folder, or has left uncommitted changes or a branch Openbar made for it there. New session tells you in one line, and **Share folder** starts it in the folder anyway. Sessions started with `/new` in Telegram or Discord do the same, and so does **Fork** in Recent for Claude Code.
- **Worktrees start from the newest commit** of the branch you have checked out, also when only the remote has it, and always have your own unpushed commits.
- **Allow checks the whole command.** With two commands waiting at once in Copilot CLI or Gemini CLI, Allow for `git push origin main` could answer the prompt for `git push origin main --force`. Where Openbar can read the terminal's screen, it now compares the whole command, file path or address with the prompt before it presses anything. When the prompt cuts it short, it presses nothing and you answer in the terminal.

The full list is in the [CHANGELOG](https://github.com/wrr-studio/OpenBar/blob/v3.21.0/CHANGELOG.md).

## Thank you

This is our last update of 2026. Thank you for using Openbar, for every star, bug report, pull request and idea, and for telling other people about it. We love you all. We'll keep building Openbar in 2027, and there's a lot more to come.

Happy New Year!
