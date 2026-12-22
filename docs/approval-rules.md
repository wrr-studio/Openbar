# Approval rules (#513)

Rules that hold for every agent: **Allow**, **Ask** or **Deny** a request
before a card shows. They live in Openbar and change no agent's config file.

On the Mac: Settings → Dynamic Island → Content → Sessions → **Rules**. On
Windows and Linux: Settings → Content → Sessions → **Rules**. Each rule has:

- **Action**: Allow, Ask or Deny.
- **What it matches**: a **command** by its first words (`npm test`,
  `git push --force`), a **file edit** by path or folder (`src`, `*.env`,
  `/etc`), or a **tool** by its name (`WebFetch`, `mcp__github*`).
- **Folder**: every project, or one folder and what is inside it.
- **Agents**: every agent, or the ones picked.
- **Outside the project only**, for a Deny or Ask command: the rule holds only
  when the command names a path, or writes to one, outside the session's
  folder (`rm -rf ../other`, `rm -rf ~`).

The list starts with suggestions, all off: Deny `rm -rf` outside the project,
`git push --force` and `sudo`; Allow `ls`, `cat`, `git status`, `git diff`
and `git log`.

## What a rule does

- **Deny**: the request is denied at once, with no card. The agent reads why:
  "Denied by an Openbar rule (rm -rf). Don't try this again; ask the user if
  it's needed." The island shows a short notice ("Denied by rule: rm -rf"),
  except for a muted or hidden session.
- **Allow**: the request is allowed at once, with no card.
- **Ask**, and a request no rule matches: the card shows as before. An Ask
  rule keeps the card even for a session in its no-ask mode, with Always
  proceed on, or for a safe command of New session.
- The session's page lists what rules did under **By rule**: "Allowed by
  rule: npm test", "Denied by rule: rm -rf".
- Rules come before Always proceed, auto mode, safe commands, sounds, the away
  card and the phone: a request a rule answers never reaches them.
- Questions and plans are never ruled on.

## How a request is matched

One matcher on every platform: `Services/ClaudeSessions/ApprovalRules.swift`
on the Mac, `windows/src-tauri/src/sessions/rules.rs` on Windows and Linux.
Both run the cases in `windows/src-tauri/src/sessions/approval_rule_cases.json`
(`Tests/ApprovalRulesTests.swift`, `cargo test sessions::rules`), and the
suggested rules there are the ones both apps offer.

- **Deny beats Ask, and Ask beats Allow.**
- **Allow** reads a command as safe commands do (#270): the whole command must
  start with the rule's words, with nothing chained (`;`, `&&`, `|`), no
  redirect, no `$( )` and no backticks. So `npm test && rm -rf x` is never
  allowed by `npm test`. A shell wrapper (`bash -lc '…'`, `powershell -Command
  '…'`) is read through. A request the island could not read whole is never
  allowed.
- **Deny and Ask** read every part of a command: each part of a chain, a
  pipe, a `$( )`, a shell's `-c` script, past `env`, `nohup` and `sudo`
  (unless the rule is `sudo` itself). The rule's flags may come in any order
  and form: `rm -rf` matches `rm -fr x` and `rm -r -f x`; `git push --force`
  matches `--force=true` but not `--force-with-lease`. So with a Deny `rm -rf`,
  `npm test && rm -rf x` is denied; without one it asks.
- **File edits**: a relative pattern is read from the session's folder; a
  glob without `/` (`*.env`) matches the file's name anywhere. Allow needs
  every file of the change to match; Deny and Ask need one.
- **Tools**: the name, with `*` as a wildcard.

## Where it happens

| Agent | How the rule's answer goes |
| --- | --- |
| Claude Code | The PermissionRequest hook's reply: `allow`, or `deny` with the rule's message. |
| Codex | The app-server's approval: `accept`, or `decline` (Codex gets no custom reason). |
| Hook agents (OpenCode, Mistral Vibe, Qwen Code, Kiro, ZCode, Qoder, TRAE, CodeBuddy, MiniMax, DeepSeek, Command Code, MiMo, Kilo, Oh My Pi) | Their own hook reply, as a click sends. |
| Gemini CLI, Copilot CLI, Goose, Grok CLI (answered with keys) | The keys a click sends, in the session's terminal. When the terminal takes no keys, the card shows again and says to answer there. |

A rule made after a card showed answers that card at the next refresh.

## Making a rule from a card

A permission card has **Make a rule…** (the list icon beside the decision
buttons). It opens the settings with the form filled in: Allow, this agent,
this project, and the command's first words (two for `git`, `npm`, `cargo`
and the like), the changed file's folder, or the tool's name. Change what is
needed, then **Add rule**.

## Storage

The Mac keeps the list as JSON in `notchSessionsApprovalRules`, part of the
settings backup. Windows and Linux keep the same JSON under
`sessions.approvalRules` in their settings. A rule is
`{id, action, target, pattern, outside?, folder?, agents, on}`; a malformed
one is skipped.
