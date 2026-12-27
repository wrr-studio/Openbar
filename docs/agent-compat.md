# Agent compatibility check

Every agent Openbar supports leans on something the agent owns: the format of its hooks file, its plugin or extension API, the events it sends. Most of them ship a new version every week. The nightly [Agent compat](../.github/workflows/agent-compat.yml) workflow takes the newest release of each one and checks that Openbar's integration still works with it, so a renamed hook event or a changed plugin API turns up in an issue the next morning, before a user has to report it (#407).

It runs at 03:17 UTC on `main`, and by hand from the Actions tab (**Agent compat › Run workflow**), where you can name the agents to check. It never runs on pull requests, and it needs no secrets, API keys or paid models.

## The three levels

### 1. Version watch

For every agent, the workflow looks up the latest release where the agent publishes it (npm, PyPI, GitHub releases, Homebrew, a download manifest) and compares it with `verified` in [`agent-compat.json`](agent-compat.json). When a newer one is out, it gets a note with the changelog link and the changelog lines that mention hooks, plugins, extensions, permissions or approvals: in the one "new releases" issue when the agent's level 2 or 3 checks passed on it that night, in the agent's own issue when they failed or CI can't run the agent.

### 2. Install and load

For every agent that installs from the command line, a job on an Ubuntu runner installs its latest release into a throwaway `HOME`. Then Openbar's own installer puts its hooks, plugin or mod in: the Linux app built from the commit, run as `openbar --agent-compat install <agent>`, which is the same Rust code the Hooks page runs. The agent has to take it. Where the agent has a headless mode that can talk to a model of our own, it runs one prompt against a stand-in model, and the stand-in island has to hear the session's events: that is the check that proves the hooks or the plugin load. Where it has a check of its own config, that check must pass with Openbar's files in it (`kimi doctor`, `droid doctor`, which also runs each hook, `dsh headless --dump-config`, `commandcode mods list`). For the rest, it only has to start with them in place, which for many agents means `--version` and proves little. For agents with a plugin, every API name Openbar's plugin calls must still be in the published package, and Openbar's row must still read Installed after the agent ran.

That turn also shows that the agent still hands its model what Openbar's prompt hook or plugin answers, which is how it is asked for [one sentence](session-sentence.md) (#658): the stand-in island gives the request, and it must be in what the stand-in model gets. This covers Claude Code, Codex, Gemini CLI, Qwen Code, CodeBuddy, TRAE CLI, OpenCode 1, Kilo Code and MiMo Code. Pi and Oh My Pi ask for it only in their terminal UI, which these turns don't have.

### 3. One real turn

Claude Code (`claude -p`) and Codex (`codex exec`) run one prompt against the stand-in model, which calls their shell tool to write a file with `echo openbar-compat`. A listener takes the island's place on the hook socket, records what arrives and answers the permission request the way the island does. The check passes when session start, the permission request, the tool's result and the end of the turn arrive in that order, Allow lets the command run, and Deny stops it.

OpenCode 2 runs the same turn through its background server (`opencode service start`, then `opencode api session.create` and `session.prompt`, driven by [`opencode_turn.py`](../.github/agent-compat/opencode_turn.py)), with the shell set to ask. There the request waits the way it does in OpenCode's terminal UI and app, and Openbar's plugin answers it with the stand-in island's Allow or Deny.

For Codex the turn uses the hooks Openbar writes into a Codex home added on the Hooks page, trusted the way Codex's hook review trusts them, which also checks Openbar's trust hashes against Codex's own. Codex's own home reaches the island through Codex's app-server instead, so Codex also starts its app-server daemon and Openbar's client (`openbar --codex-probe`) has to join it and list the loaded threads.

Other agents stop at level 2 for a reason of their own. Openbar can't answer Gemini CLI's prompts (its hooks only hear of them), so there is no Allow or Deny to check, and OpenCode 1's `opencode run` turns down every permission itself before OpenCode's plugin sees it.

## The stand-ins

Nothing in the check pays for a model. [`mock_model.py`](../.github/agent-compat/mock_model.py) speaks just enough of the Anthropic Messages API, the OpenAI Responses and Chat Completions APIs and the Gemini API for one turn: its first answer calls the agent's shell tool, and once the tool's result is in the conversation it says "done". Each agent is pointed at it the way the agent allows: `ANTHROPIC_BASE_URL` for Claude Code, a model provider in `config.toml` for Codex and TRAE CLI, `GOOGLE_GEMINI_BASE_URL` for Gemini CLI, and an OpenAI-compatible provider for OpenCode and its forks, Pi, Oh My Pi, Qwen Code and CodeBuddy.

[`hook_listener.py`](../.github/agent-compat/hook_listener.py) takes the island's place on its Unix socket. Its answers come from [`answers.json`](../.github/agent-compat/answers.json), and a Rust test in `hooks/agent_compat.rs` keeps that file equal to what the island itself sends.

The issue asked for API keys in repository secrets for level 3. The check uses the stand-in model instead. It is free, and it answers the same way every night, so a failed turn points at the agent.

## The agents

Openbar's app knows 32 agents (`ClaudeSessionProvider` in the Mac app, `Provider` in the Rust app, without the "Other tool" rows people add by hand). The check adds rows of its own: OpenCode 2, which ships as a new package with a new plugin API; Claude Desktop, whose Code tab runs Claude Code; and the apps and IDEs that read an agent's hooks file or plugin but are released apart from its CLI (the Cursor app, Google Antigravity's app and IDE, the Qoder and CodeBuddy IDEs, and Kilo Desktop), so their releases are watched too.

| Agent | Installs on a Linux runner | Headless mode | Level | What runs each night |
|---|---|---|---|---|
| Claude Code | npm `@anthropic-ai/claude-code` | Yes, `claude -p` | 3 | Install, Openbar's installer, start, a turn: events in order, Allow runs, Deny stops |
| Codex | npm `@openai/codex` | Yes, `codex exec` | 3 | Install, Openbar's installer, start, a turn: events in order, Allow runs, Deny stops, Openbar's app-server client joins |
| Gemini CLI | npm `@google/gemini-cli` | Yes, `gemini -p` | 2 | Install, Openbar's installer, start, a turn reaches the island |
| Copilot CLI | npm `@github/copilot` | Yes, `copilot -p`, with a GitHub sign-in | 2 | Install, Openbar's installer, start |
| OpenCode | npm `opencode-ai` (OpenCode 1) | Yes, `opencode run` | 2 | Install, Openbar's installer, start, plugin API names, a turn reaches the island |
| OpenCode 2 | npm `@opencode/cli` | Yes, through its background server (`opencode api`) | 3 | Install, Openbar's installer, start, plugin API names, a turn through its server: events in order, Allow runs, Deny stops |
| Cursor | the app: download page; `cursor-agent`: cursor.com/install (needs a Cursor sign-in to run) | Yes, `cursor-agent -p`, with a Cursor sign-in | 1 | Version watch; a new release needs a manual check |
| Cursor app | the app: download page | No | 1 | Version watch; a new release needs a manual check |
| Pi | npm `@earendil-works/pi-coding-agent` | Yes, `pi -p` | 2 | Install, Openbar's installer, start, plugin API names, a turn reaches the island |
| Mistral Vibe | PyPI `mistral-vibe` (uv) | Yes, `vibe --prompt` | 2 | Install, Openbar's installer, start |
| Devin CLI | cli.devin.ai/install.sh (sign-in needed to run) | Yes, with a Devin account | 2 | Install, Openbar's installer, start |
| Google Antigravity | the app and IDE: download page; `agy`: antigravity.google/cli/install.sh (Google sign-in to run) | Yes, `agy`, with a Google sign-in | 1 | Version watch; a new release needs a manual check |
| Google Antigravity app | the app: download page | No | 1 | Version watch; a new release needs a manual check |
| Google Antigravity IDE | the IDE: download page | No | 1 | Version watch; a new release needs a manual check |
| Grok CLI | npm `@xai-official/grok` | Yes, `grok -p` | 2 | Install, Openbar's installer, start |
| ZCode | no released CLI: built from source with pnpm; the desktop app from its releases | No released CLI | 1 | Version watch; a new release needs a manual check |
| Hermes | the repo's scripts/install.sh (git clone and uv) | Yes, `hermes chat -q` | 2 | Install, Openbar's installer, start |
| Qwen Code | npm `@qwen-code/qwen-code` | Yes, `qwen -p` | 2 | Install, Openbar's installer, start, a turn reaches the island |
| Factory Droid | npm `droid` | Yes, `droid exec` | 2 | Install, Openbar's installer, start, its own check (`droid doctor`) |
| Cline | npm `cline` (the CLI; the VS Code extension from its marketplace) | Yes, `cline` task mode | 2 | Install, start (Openbar adds nothing to it) |
| Kimi Code | npm `@moonshot-ai/kimi-code` | Yes, `kimi --print` | 2 | Install, Openbar's installer, start, its own check (`kimi doctor`) |
| Kiro CLI | release tarball from its manifest (AWS Builder ID sign-in to run) | Yes, `kiro-cli chat --no-interactive`, with a sign-in | 2 | Install, Openbar's installer, start |
| OpenClaw | npm `openclaw` (Node 24.16 or later) | Yes, its gateway (`openclaw gateway run`) | 2 | Install, Openbar's installer, start, plugin API names |
| Goose | download_cli.sh from its GitHub releases | Yes, `goose run -t` | 2 | Install, start (Openbar adds nothing to it) |
| Aider | PyPI `aider-chat` (uv, Python 3.12) | Yes, `aider --message` | 2 | Install, start (Openbar adds nothing to it) |
| Amp | npm `@ampcode/cli` (an Amp account to run a thread) | Yes, `amp -x`, with an Amp account | 2 | Install, Openbar's installer, start, plugin API names, a turn reaches the island |
| DeepSeek Harness | npm `@deepseek-ai/dsh` | Yes, `dsh headless` | 2 | Install, Openbar's installer, start, its own check (`dsh headless --dump-config`), plugin API names |
| CodeBuddy | npm `@tencent-ai/codebuddy-code` (the CLI; the IDE has no Linux build) | Yes, `codebuddy -p` | 2 | Install, Openbar's installer, start, a turn reaches the island |
| CodeBuddy IDE | none: no Linux build | No | 1 | Version watch; a new release needs a manual check |
| Command Code | npm `command-code` | Yes, `cmd -p` | 2 | Install, Openbar's installer, start, its own check (`commandcode mods list`), plugin API names |
| MiniMax Code CLI | npm `@minimax-ai/code` | Yes, `mcode -p` | 2 | Install, Openbar's installer, start |
| MiMo Code | npm `@mimo-ai/cli` | Yes, `mimo run` | 2 | Install, Openbar's installer, start, plugin API names, a turn reaches the island |
| Oh My Pi | its GitHub release binary `omp-linux-<arch>` | Yes, `omp -p` | 2 | Install, Openbar's installer, start, plugin API names, a turn reaches the island |
| Qoder | npm `@qoder-ai/qodercli` (a Qoder account to run; the IDE from its download page) | Yes, `qodercli -p`, with a Qoder account | 2 | Install, Openbar's installer, start |
| Qoder IDE | the IDE: a .deb or .rpm from its download page (a Qoder account to run) | No | 1 | Version watch; a new release needs a manual check |
| Kilo Code | npm `@kilocode/cli` | Yes, `kilo run` | 2 | Install, Openbar's installer, start, plugin API names, a turn reaches the island |
| Kilo Desktop | the app: a .deb or .rpm from its GitHub releases | No | 1 | Version watch; a new release needs a manual check |
| Trae | the TRAE IDE: download page, sign-in needed | No | 1 | Version watch; a new release needs a manual check |
| Trae CLI | trae.cn/trae-cli/install_v2.sh | Yes, `traecli exec` | 2 | Install, Openbar's installer, start, a turn reaches the island |
| Claude Desktop | none: no Linux build | No | 1 | Version watch; a new release needs a manual check |

Level 1 only: the apps and IDEs, which install through a GUI (the TRAE IDE, Claude Desktop, the Cursor app, Google Antigravity's app and IDE, the Qoder and CodeBuddy IDEs, Kilo Desktop), and ZCode, whose CLI has no release to install. The Cursor and Google Antigravity rows watch their CLIs (`cursor-agent`, `agy`) and stay at level 1 too: the hooks file those CLIs read is the app's, so a new release needs a look by hand either way. Their CLIs install from a script and could get the same install-and-start check as Devin CLI's if that turns out useful. Their own issue says that a new version needs a manual check. The Qoder and CodeBuddy IDEs share their CLIs' hooks files, so the CLI's check covers the file; the IDEs' own releases get their own rows and a manual check. Kilo Desktop loads the plugin the Kilo Code row checks and ships several previews of one version a day, so its row reads only the version number.

Some CLIs install and start without an account but can't run a prompt without one: Copilot CLI, Devin CLI, Kiro CLI, Amp and Qoder. For those, level 2 is the install, Openbar's installer and a start with Openbar's files in place. Amp's own plugin runner (`amp plugins exec`) loads Openbar's plugin and hands it an event without an account, so Amp's plugin is checked to load and to reach the island. Cline, Goose and Aider get nothing from Openbar (it reads the sessions they keep), so their level 2 is the install and a start.

The headless modes in the table come from each agent's documentation; the ones with a turn in the last column were run against the stand-in model.

## When something fails

Each agent has at most one open issue, labelled `agent-compat` and titled "Agent check: <agent>", for what needs a person: a failing check, or a release of an agent CI can't run. New releases whose checks passed share one more issue, "Agent check: new releases". The workflow makes the label when it isn't there.

- A check that fails opens the issue, or comments on the one already open, with the version, the step that failed and the end of its log. The run's artifacts hold the rest: the events the stand-in island heard and the requests the stand-in model got.
- A check that fails again adds a comment, not a second issue.
- A check that passes after failing says "Passing again", so the issue can be closed.
- A new release of a level 1 agent, or one whose checks failed or didn't run, gets one note per version in the agent's issue: it needs a manual check.
- A new release whose level 2 or 3 checks passed opens no issue of its own. The night's releases go in one comment on the "new releases" issue, each once, with their changelog lines. The issue is opened once; close it when you've read it, and the next nights' comments still go to it. A release CI didn't install itself (one out between the lookup and the install) goes to the agent's own issue instead.
- A version lookup that stops working because the source moved (a page or package gone) is said once, and once more when it works again; a network hiccup is not reported.

The issues' bodies keep a hidden state line that the next run reads (what failed, which versions were noted). Closing the issue starts afresh: the next failure or a release not noted before opens a new one. Releases noted in the agent's last closed issue are not noted again. If Openbar's own build fails, no agent is blamed: the run is red, the build job says why, and new releases of the agents CI installs wait to be noted until their checks run.

## Bumping the verified version

When an agent's issue notes a new release (and now and then for the ones in the "new releases" issue, so their changelog lines start from a recent version):

1. Read the changelog lines in the note, and the full changelog when they touch hooks, plugins or permissions.
2. For a level 1 agent, try the new version with Openbar by hand. For a level 2 or 3 agent, look at the night's run for that agent.
3. Set `verified` for the agent in `agent-compat.json` to the version you checked, and say where you checked it in `verifiedFrom`, in a pull request.
4. Close the issue once nothing else in it is open.

## Checking by hand

From **Actions › Agent compat › Run workflow**: `agents` takes ids from `agent-compat.json` (`claude,codex`), empty for all. `break` breaks one agent's setup on purpose to see the reporting work: `<agent>:hook-event` renames an event the agent's turn must hear in what Openbar wrote (as an agent renaming its event would look), so it takes an agent with a turn; `<agent>:plugin-api` looks for an API name no package has, so it takes an agent whose plugin names are checked. The run stops at its start when the break can't show. Try it in a fork or a private copy of the repository, since it opens a real issue.

Locally, on Linux, with the app built (`cargo build` in `windows/src-tauri`, after `bun run build` in `windows/`):

```sh
python3 .github/agent-compat/check.py claude --openbar windows/src-tauri/target/debug/openbar-windows --out claude.json
python3 .github/agent-compat/versions.py --agents claude,codex --out versions.json
python3 .github/agent-compat/issues.py --versions versions.json --results . --dry-run
python3 -m unittest discover -s .github/agent-compat -p "test_*.py"
```

`check.py` installs into a temporary folder and leaves your own `~/.claude`, `~/.codex` and the rest alone: `HOME` and the XDG folders point into it.

## Adding an agent

[CONTRIBUTING.md](../CONTRIBUTING.md#the-nightly-agent-check) says what a new integration adds here.

## What was found when the check was built

- OpenCode 2 (`@opencode/cli`, 2.4.5 on 2026-12-08) didn't run Openbar's plugin: it found the file in `~/.config/opencode/plugins` but rejected it, as its plugin API is a new one. The same file now carries a half for each version (#424), and the `opencode-v2` row runs a full turn through OpenCode 2's background server.
- `opencode run` turns down every permission itself, on OpenCode 1 and 2, so the island's Allow and Deny can't be driven through it. OpenCode 1's turn, and Kilo Code's and MiMo Code's, allow the shell in their config and check the plugin's events; OpenCode 2's goes through its server instead.
