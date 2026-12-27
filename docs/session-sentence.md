# One sentence when a turn ends

When a session's turn ends, Openbar shows one sentence: what the session did and, when it wants something from you, what that is (#658). For example "Fixed the login redirect and the tests pass. Should the old links redirect too?" The full reply stays one click away. It works the same on the Mac, Windows and Linux.

## Where it shows

- **The session's row**: the sentence on one line, beside **Done · 2 open**.
- **The notice when a turn ends**: **Done after 4m** and the sentence, on up to two lines.
- **The session's page**: the sentence at the top, then [Handoff](session-handoff.md), then the last reply. A line the page already shows above is left out of the reply below it.
- **While you were away**: the sentence on each session's tile. The card closes by itself after 15 seconds; **While you were away** on the Sessions page opens it again.

The part that asks you something is heavier and has its own icon. A sentence that doesn't fit is cut at a word, and the tooltip has all of it. Messages on [your phone](away-notifications.md) don't change: they carry the agent's own words.

## Where the sentence comes from

Openbar asks no AI service. It takes the first of these that is there:

1. **The agent's own line.** With **Ask the agent** on, each prompt also asks the agent to end its reply with one `TL;DR:` line in your language.
2. **Claude Code's recap**, the short text it writes about a session you left for a few minutes. It can come after the turn ended, and then takes the place of the sentence that is there. One that comes after your next prompt is dropped.
3. **The reply itself.** Its last sentence when that is a question, otherwise its first one, after what Handoff knows ("4 files, tests passed"). A short reply is shown as it is.

A turn that was stopped, failed or ran into a limit keeps its own state and gets no sentence. Only the main session's reply counts, never a subagent's or a teammate's.

## When the session asks something

A reply whose last paragraph ends with a question mark, outside code, quotes and links, leaves the session at **Has a question** instead of **Done**, in its row and on the closed island. It sorts below permission requests and above finished sessions, until you look at it.

Most such questions are offers ("Want me to commit it?"), so by themselves they make no extra noise. With **Ask the agent** on, the agent marks the questions it can't go on without, and only those use the question's sound and your phone's **asks a question** setting.

## Settings › Sessions › Short summary

| Choice | What it does |
|---|---|
| Off | no sentence; a session that ends on a question still says so |
| **When there is one** (default) | the recap and the reply; nothing is added to your prompts and no tokens are used |
| Ask the agent | all three; the request uses some tokens in each prompt, and the line shows in the agent's own window too |

With **Show previews** off there is no sentence and the reply isn't read, so the row says only **Done**. With **Don't send code** on, nothing of the sentence goes to the phone.

## Which agents can be asked

The request is added out of sight, through what each agent offers for it. An agent that can't be asked, or doesn't do as asked, gets its sentence from the reply.

| Agent | How it is asked |
|---|---|
| Claude Code | its prompt hook, in the terminal, the editors and Claude Desktop's Code tab |
| Codex | a second part of a prompt sent from Openbar; the prompt hook in a Codex home added on the Hooks page |
| Gemini CLI, Qwen Code, Kimi Code, Factory Droid, Devin CLI, Qoder, CodeBuddy, ZCode, MiniMax Code, TRAE CLI, Kiro CLI, Mistral Vibe, Hermes, Google Antigravity | the prompt hook Openbar already has there |
| Pi, Oh My Pi, OpenCode 1, Kilo Code, MiMo Code, Amp, OpenClaw, DeepSeek Harness, Command Code | Openbar's own plugin inside the agent |
| Copilot CLI, Cursor | once, when a session starts, so it may be forgotten in a long one |
| OpenCode 2, Grok CLI, Cline, Goose, Aider, the TRAE IDE | not asked |

Checked in a real terminal, against a stand-in model that says what it was sent: the request reached the model from Claude Code 2.1.358, Codex 0.180.0, Gemini CLI 0.74.1, Qwen Code 0.32.0, Kimi Code 2.11.0, CodeBuddy 2.192.0, TRAE CLI 0.226.0, Mistral Vibe 3.2.9, Copilot CLI 1.0.129, Hermes 1.1.1, Pi 1.12.0, Oh My Pi 19.8.14, OpenCode 1.19.6, Kilo Code 7.11.3 and MiMo Code 0.1.18. The others follow their documentation: Factory Droid, Devin CLI, Qoder, Kiro CLI and Command Code want an account before they take a prompt.

## When nothing is asked

The request would break a script that reads the agent's output, so it goes only where a person sits:

- Claude Code says itself whether it runs in a terminal, an editor or an app. `claude -p`, the SDKs and jobs in the background are never asked, and their output is what it was.
- For the other agents Openbar reads the agent process's command line. A run told to answer one prompt and quit (`exec`, `run`, `-p`, `--print`, `--output-format` and the like), one that serves another program, and one whose command line can't be read are not asked. On the Mac and Linux, Kimi Code and MiniMax Code write their name over their command line, so they are asked when they read from a terminal and write to one. An agent that is only fed through a pipe, with nothing on its command line to say so, can't be told from one in a terminal.
- Slash commands such as `/compact`, subagents' prompts and chats an agent answers in another app are left alone.
- On a remote host or in a container, Claude Code is asked through the same connection as its other hooks. Other agents there are not, since Openbar can't see their command line.
- Sessions you hid are not asked.

An agent waits for the island a second at most. When a prompt wants a strict format, that format wins: the request tells the agent to leave the line out.

## Reading the line

The label can be bold, in a list or a code block, in the middle of the reply or there twice, and it can be translated. When the agent writes `TL;DR?:` it can't go on without your answer. A reply too long to keep whole keeps its last paragraph, so the line isn't lost with the rest.

The replies the reader is tested with are in `Tests/Fixtures/session-sentences.json`, and each agent's request and answer in `Tests/Fixtures/session-sentence-agents.json`. The Mac tests and the Windows/Linux tests both read them, so both sides show the same sentence. The nightly [agent check](agent-compat.md) sees that the request still reaches the model.

## Privacy

The sentence is worked out on your computer from the reply the Sessions page already reads, and kept in memory with it. The request is the same fixed text for everyone and says nothing about you or your project. [PRIVACY.md](PRIVACY.md) has the rest.

Code: `Services/ClaudeSessions/SessionSentence.swift`, `SessionSentenceAgents.swift` and `Services/Notch/NotchSentenceFit.swift` on the Mac; `windows/src-tauri/src/sessions/sentence.rs`, `sentence_ask.rs` and `windows/src/sessions/SentenceLine.tsx` on Windows and Linux.
