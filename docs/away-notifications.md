# Notifications away from the computer (#214, #497)

Step away and a session that needs you just waits until you come back. This
feature sends it to your phone instead, through a Telegram or a Discord bot you
make yourself. Both get everything: each request with the island's buttons, a
thread per session that reads like a chat with the agent (without threads, a
live card per session), and the chance to write to a session or start a new
one. Telegram and Discord can be on at the same time.

Everything here is off until you set it up, and Settings says what is sent and
to whom before you start. It works the same on Mac, Windows and Linux. The
step-by-step guide with pictures is at [openbar.run/phone](https://openbar.run/phone).

## Where it lives

Settings › **Phone**, one page on the Mac, Windows and Linux. It opens with
what leaves the computer, then has:

- **When to send**, shared by every channel: after a few minutes without
  keyboard or mouse input (five by default), or as soon as the screen locks.
  **Send even while I'm at the computer** skips the wait.
- **Telegram** and **Discord**, each set up with a bot you make yourself. Each
  says how it stands: Off, Waiting for the code or Connected. The steps are in
  the one you open.
- **Discord webhook**, shown only where a webhook was set up before the
  Discord bot existed (see [Discord's old webhook](#discords-old-webhook)).

The island's quiet hours and muted folders apply to both channels. A muted
or hidden folder sends nothing. In quiet hours Telegram and Discord messages
arrive without a sound. A permission ask still rings when the island lets
asks through quiet hours.

Each channel picks what it hears of: **needs permission**, **asks a
question**, **finishes a turn**, **stops on an error**, **hits a plan limit**,
**continued after the limit** (Openbar sent `continue` once the limit reset;
see Settings › Sessions › Continue after the limit resets). Both bots start
with all six. A turn that ends on a question the agent marked as one it can't
go on without counts as **asks a question** (see [the sentence when a turn
ends](session-sentence.md)); any other question at the end is a finished turn.

**Don't send code** is per channel. With it on, a message holds only the
agent, the project, the session's name and the kind of request ("wants to run
a command", or in a thread "Can I run this?" and that it's hidden). Allow and
Deny still work.

## Telegram

Everything below the setup is about Telegram, and the Discord bot works the
same way; [Discord](#discord) lists where it differs.

### Setting it up

1. **Open BotFather** in Settings opens `t.me/BotFather`. Send `/newbot`,
   give the bot a name and a username that ends in `bot`.
2. BotFather replies with a token. Paste it into Settings and press
   **Connect**. Openbar checks it with Telegram and keeps it in the macOS
   keychain, Windows Credential Manager or the Linux keyring (GNOME Keyring,
   KWallet). It never goes into a settings file.
3. Openbar shows a QR code and a link, `t.me/<your bot>?start=<code>`. Scan
   it, or press **Open in Telegram**, then press **Start** in Telegram; there's
   no code to type. Sending the bot the code works too (**Copy code** copies
   it). The bot answers "Connected to <computer>".
4. **Send a test message** puts a test request with Allow and Deny on the
   phone. Its buttons answer nothing; they only show that taps come back.

The code works for ten minutes and stops after five wrong tries; **Link a
phone** makes a new one. Use one bot per computer: Telegram lets only one
program read a bot's messages at a time.

### What arrives

- A request rings. Without threads it starts with the agent, the project and
  the session's name; in a session's thread it asks in one line ("Can I run
  this?"). Then comes what it wants: the command (up to about 3,500 characters, then "N more
  characters. The full request is on the computer."), the files a change
  touches with up to 40 diff lines, a question with its options, or the plan.
  The buttons are the island's: Deny, Always where the island offers it
  (Claude Code's rules; for Codex, the rest of the turn) and Allow; Keep
  planning and Approve for a plan; the options, Send and Skip for a question.
  Reply to a question's message to give your own answer.
- Without threads, a card per session while you're away. One quiet message a turn, edited
  at most every four seconds with what the island's row says: the phase
  (Working, Running, Needs permission, Needs you, Done…), since when, what it
  runs, its tasks and the last thing it said. **Write to this session** and,
  while a Claude Code turn runs where the island can stop it, **Stop**. When
  you come back to the computer the card says "Paused while you're at the
  computer". When the turn ends, the card makes way for the message about the
  end.
- The end of a turn rings: finished (with the reply the turn ended on; for
  Claude Code none when the turn said nothing of its own, such as one that
  only ran a command), stopped on an error, or stopped at a plan's limit. Reply to it
  to send the next prompt.

Once a request is answered its message ends with a short mark ("✓ Allowed",
"✕ Denied", "✓ Ada") and loses its buttons. Answered on the computer, it says
so. If the request changed after its message went out, the old buttons don't
answer the new one.

### Writing to sessions

- Write in a session's thread, reply to any message of a session, or tap
  **Write to this session**; without threads the next messages go there
  until you pick another.
- A plain message with only one session that can take it goes there. With
  several, the bot asks which and keeps your text until you tap one.
- `/sessions` lists what runs, with Write and Stop.
- `/new` starts a session: pick a folder you started sessions in before, then
  the agent, then, for Claude Code, Codex and Grok CLI, the model and its effort,
  then send the prompt: words, up to five pictures, or both. The model and effort
  it last started with come first, marked ✓; a model that takes no effort
  skips that step. While another agent uses that folder, the session gets
  [a copy of its own](session-worktrees.md). On the Mac it starts the way the island's New session would
  in that folder, with its last account and background choice, and the model
  and effort picked become the folder's last ones there too. On Windows and
  Linux the phone keeps its own last picks (New session's choices stay in the
  island) and starts the agent in a terminal.
- `/model`, written in a session's thread or as a reply to one of its
  messages, switches that session to another model and effort from its next
  turn. Claude Code on this computer gets its own `/model` and `/effort`
  typed between turns, as if you typed them (Claude Code also keeps the model
  as your default for new sessions, as it does when you type `/model`
  yourself); a session at work says so before any button. When Claude Code
  asks "Switch model?" first (it does while it still holds the conversation
  cached), Openbar takes its Yes, but never a permission, a request it holds,
  or a question a PreModelSwitch hook of yours asks. The phone says it
  switched only once Claude Code's transcript does; otherwise it says the
  session didn't switch, to check on the computer. A Codex session Openbar
  runs itself with no terminal takes them as its thread's settings; it offers
  only Codex's listed models and levels. Codex in a terminal, a session on
  another host and other agents answer that their model can't be changed
  from the phone. Buttons of an earlier step or an earlier /new pick nothing.
- `/diff`, written in a session's thread or as a reply to one of its
  messages, sends that session's uncommitted changes: everything in its git
  checkout against the last commit, staged or not, new files too. Ignored
  files stay out, and so do new files that are hidden or named like a secret
  (a `.env` nobody ignored, say); the summary counts those. Openbar reads
  them through a copy of the index, so the checkout's own index never
  changes, and runs nothing the checkout's settings name (no fsmonitor,
  external diff or textconv). A summary comes first, one line a file
  (`+12 −3 path`, `binary` for a binary file) for up to ten files, then how
  many more. Up to three files and about 3,000 characters show under it as
  diff blocks; anything longer comes as a `<project>.diff` file after it, up
  to 10 MB. With **Don't send code** on, for a session on another host, a
  folder outside git or no changes, it says so in one line.
- `/mode`, written in a session's thread or as a reply to one of its
  messages, switches that session between Default, Accept edits and Plan.
  Claude Code gets Plan through its own `/plan`, typed between turns, in any
  terminal the island types into (not in Orca's agent chats, which take
  neither `/plan` nor keys). Default and Accept edits are its
  Shift+Tab, pressed only where Openbar can both read the terminal's screen
  and press a key on its own: it reads the mode line after each press and
  stops once it shows the mode you picked. It presses on past bypass and
  auto mode rather than stop there, and when something cuts the presses
  short, the phone says which mode the session was left in. Terminal.app, Ghostty and editors' terminals
  offer Plan only, since a key pressed there also sends what you left typed.
  A Codex session Openbar runs itself with no terminal offers Default and
  Auto-accept, as its thread's settings: Auto-accept runs commands and edits
  without asking, inside the project only, never with full access. A session
  at work or waiting on a request says so first; Codex in a terminal and
  other agents answer that their mode can't be changed from the phone.
- `/compact`, in the same places, compacts the session's conversation
  between turns, as the island's Compact does: Claude Code gets its own
  `/compact`, and a Codex session Openbar runs itself compacts its thread.
  The phone says when it has started.
- `/usage` shows the plan limits the island read last for its AI section,
  for each agent and account it knows: how much of each window is used (or
  left, when the island shows what's left) and when it resets. A reading
  older than half an hour is marked as old. Limits are read while the
  island is on with its AI section, or Sessions' plan limits, on; they come once Claude Code,
  Codex or Grok CLI is signed in, or with a Codex turn. A limit in money
  (Grok's pay as you go, an xAI API team's spending limit) goes by its name. With none to show, it says
  which of the two holds.
- `/resume` lists what Recent offers, up to eight sessions, as buttons. Pick
  one, then where it goes on: in the background, when that session can, or in
  a terminal on the computer. A Codex session going on in the background asks
  for its prompt first, which can be pictures too. Its thread shows up once it
  runs, and buttons of an earlier step pick nothing.
- `/stop`, written in a session's thread, stops that session's turn, as Escape
  would: Claude Code in a terminal the island can stop. Other agents answer
  that Openbar can't stop them from here. Stopped before Claude wrote
  anything, Claude Code puts the prompt back in its input; Openbar clears it,
  so the next message goes in alone, and the turn ends without a finished
  message.
- `/help` says all this in the chat.

A typed message goes into the session like one typed in the island. A reply
can't reach a session that is waiting on a request (answer that first) or one
in an app the island can't type into. Where the words and their Return go
apart (iTerm2, Ghostty, tmux, zellij, Herdr, cmux, WezTerm, kitty, Alacritty,
Warp, JetBrains on the Mac; the Windows console and Windows Terminal; tmux,
kitty, Alacritty, Warp, zellij, Herdr, WezTerm, GNOME Terminal, Konsole, Xfce
Terminal and Ghostty on Linux), the session is looked at again right before
the Return: if it started asking something while the words went in, the Return
isn't pressed, as Claude Code's dialog would take it for its first choice, a
Yes. The bot says so, and the words may still be typed in its prompt; the
island empties its reply field for the same reason. A Return that fails once
the words went in is said as that too. Terminal.app sends the Return with the
words, so there only the look before typing guards it.

### Finishing the work

After the message about a finished turn comes one about its work (#618), with
the same next steps as [the strip in the island](session-handoff.md#finishing-the-work):

- **Commit** and **Commit and open PR** show the message and the files first,
  and commit when you confirm. Only the files the session changed go in; to
  pick others or change the message, use the computer.
- **Open draft PR** or **Push** when the commits are there already.
- While checks run, GitHub is asked about every half a minute, and the result
  comes as a message of its own. A failed check has **Show log** and **Let
  Claude fix it**, which shows you the text before it goes to the agent.
- **Clean up** asks first, and works once the pull request is merged.
  **Keep** leaves the worktree alone.

Buttons go from a message once one is used, or once the step was taken on the
computer or the agent works again. With Don't send code on, the changes, the
file names and the log stay on the computer.

### A thread per session

Turn on Threaded Mode for your bot in BotFather (open BotFather's app, pick
the bot, Bot Settings), and each session gets its own thread in the chat,
named after its project and session. The thread starts with the session's
figure, in the costume it wears on the island, and then reads like a chat
with the agent:

- What the agent writes comes as its own messages, rendered from Markdown:
  what it says on the way quietly, the reply its turn ends on with a sound.
  A reply goes once it's written: another follows it, a tool started after
  it, or it stayed the same four seconds.
- What it does on the way comes between its words, a line a tool, marked as
  the island marks it: `◌` while it runs, `✓` done, `✗` failed, then the
  tool and what it works on (`✓ Bash npm test`, `◌ Edit login.ts`).
  The lines between two of its replies share one quiet message, ten lines
  at most, then a new one. It goes three seconds after its first tool
  started and is then edited as the tools go, at most every three seconds,
  so the thread reads in the order things happened: words the agent wrote
  before a tool come above its line even when they reach Openbar after the
  tool did, and a line that went before such words moves below them. Once
  the turn ends its lines go with its end, after any words still on their
  way (two seconds at most), and stay as they last were.
- While it works, the thread shows "typing…".
- A request is one line in the agent's voice ("Can I run this?", "Can I
  make this change?", "Here's my plan.", or the question itself) with what
  it's about and the buttons. Answering a question by writing in the thread
  works too.
- Anything you write in the thread goes to that session, and a 👍 on your
  message says it arrived. A photo, and words sent right after it (within
  four seconds), go together as one message.
- No headers, no card and no hints: the thread's name and figure say whose
  it is.

A command answers in the thread you send it in, and the test message goes to
the main chat. Settings says whether threads are on; turning Threaded Mode on
while Openbar runs takes effect within a minute, or within seconds while
Settings › Phone shows the hint to turn it on. With **Show previews** off
or **Don't send code** on, the agent's words don't come, and the end of a
turn just says "Done."; with Show previews off a step names its tool alone,
and with Don't send code on no steps come. The switch that keeps a card per
session up to date also governs the words and steps during a turn and
"typing…": turned off, only the reply a turn ends on comes. Steps that ran
while you were at the computer never come later.

Without threads everything goes to the one chat, and each session's figure
comes once, before its first message. If you delete or close a session's
thread, the next message about that session starts a new one.

### Pictures

- The pictures the agent names go to the phone: image files any of its
  replies in a turn names, as a path, a `file://` link, a Markdown image
  (`![…](…)`) or a path in angle brackets, and image files a shell command of
  that turn made (Bash, Codex's commands, PowerShell). In a session's thread,
  the pictures a reply names come right after it while the session works.
  The others follow the message about the turn's end, or, when the end of a
  turn isn't one of the events sent, the turn's last words in its thread.
  PNG, JPEG, GIF and WebP, up to four a turn and 10 MB each, none of them
  twice; several come as an album. They need **Show previews** on, as the
  agent's words do. With **Don't send code** on, or from a session on
  another host, no pictures go.
- Claude Code is told, out of sight, that a message came from the phone: the
  person reads the replies there and can't open links or files on the
  computer, so a picture is best saved as a PNG or JPEG file and named by its
  full path. It hears this from its prompt hook, so the prompt shows as you
  wrote it, in the terminal and in the island. Codex hears it as an extra
  part of the prompt, which its terminal would show, so only a Codex session
  Openbar runs itself with no terminal (started from New session in the
  background, or brought back from Recent, since Openbar last started) is
  told. Codex in a terminal and
  other agents aren't told. Nothing is told while no pictures would go: with
  **Show previews** off, **Don't send code** on, or to a session on another
  host.
- Send the bot a photo in a session's thread, or as a reply to one of its
  messages, and it goes to that session as an attached picture, with the
  photo's caption as the message. Several photos sent together (up to five) go
  as one message. A photo can be `/new`'s prompt as well, with a caption or
  alone, and the session starts with it. Words or a voice note sent within a
  few seconds of photos without a caption go with them. When a photo can't be
  fetched, the bot says so and the caption goes alone; with no caption nothing
  is sent or started, and you can send the photo again. Agents that read only
  text (Gemini CLI, Copilot CLI, OpenCode and others heard through hooks) get
  the picture's file path after the words instead, as they do for a picture
  added to a reply in the island. A session on another host can't take
  pictures. Files that aren't photos or voice notes stay in Telegram, and the
  bot says so.
- A voice note works like typed words, in a session's thread, as a reply to
  one of its messages, or as `/new`'s prompt. It's heard on this computer,
  in voice replies' language: on the Mac by Apple's recognizer (on macOS 26
  Dictation's, which fetches a language's model from Apple the first time;
  before 26 the on-device one, only once voice replies were allowed to use
  it), on Windows and Linux by voice replies' speech model, which Settings
  downloads. The bot answers it with the words it heard, in italics (only
  their start when they're long), and they go to the session as if typed,
  never as a command. Up to five
  minutes; a longer one, one that isn't Ogg/Opus, silence or no model yet
  gets one line instead. The audio isn't kept.
- Files the agent links go too: a PDF or a text file (`txt`, `log`, `md`,
  `csv`, `json`, `diff`, `patch`) a reply links in Markdown by its absolute
  path (`[report](/path/to/report.pdf)`, or a `file://` address), as a
  document after the reply's pictures. A path only written, or a link shown
  as code, sends nothing. A file goes only from the session's git checkout
  (its folder, when it isn't in one) or a temp folder, with links followed,
  never from the home folder itself; never anything hidden (a part of its
  path starting with a dot, such as `.env` or `.ssh`) or named like a secret
  (`credentials`, `secret`, `token`, `password`, `id_rsa` and the like); up
  to 20 MB each and four a turn, apart from the four pictures. With **Don't
  send code** on only a PDF goes. Claude Code and Codex are told how, in the
  same hint as for pictures.
- `/screen` sends a screenshot of the computer's screen: the main display on
  the Mac, the one under the pointer on Windows and Linux. The Mac leaves
  Openbar's own windows out and Windows the island; on Linux the island can
  show in it. Turn off **Screenshots on request** in Settings to stop it; with
  **Don't send code** on it sends nothing and says why. On the Mac, Openbar
  needs the Screen Recording permission for it; on Wayland, `grim` or
  Spectacle.

An agent's Markdown shows as Telegram formatting: bold, italics, inline
code, code blocks, lists and links. A link to a file on the computer, which
the phone can't open, shows as its label alone, as Claude Code shows it.

## Discord

### Setting it up

1. **Open the Developer Portal** in Settings opens
   `discord.com/developers/applications`. Press **New Application**, give it a
   name, open **Bot** and press **Reset Token**.
2. On the same Bot page, turn on **Message Content Intent**. Without it the
   bot can't read what you write, and Settings says so.
3. Paste the token into Settings and press **Connect**. Openbar checks it with
   Discord and keeps it in the macOS keychain, Windows Credential Manager or
   the Linux keyring.
4. **Add to server** opens Discord's page for adding the bot to a server. A
   server only you are on keeps everything to yourself; making one takes a
   moment in Discord (the **+** in the server list).
5. Settings shows a code. Send it in the channel where your sessions should go,
   or in a direct message to the bot. The bot answers "Connected to
   <computer>". **Copy code** copies it; it works for ten minutes and stops
   after five wrong tries.

Link one channel per computer. Two computers can share a bot, each with its
own channel; Settings warns when another computer posts to the same one.

### Where it differs from Telegram

- Each session gets a private thread in the linked channel, and you're added
  to it, so its messages reach you the way thread messages do in Discord.
  Linked in a direct message there are no threads: sessions share the chat
  and each gets a live card, as Telegram without threads does.
- The commands are Discord's slash commands: type `/` and pick `/sessions`,
  `/new`, `/stop`, `/model`, `/diff`, `/mode`, `/compact`, `/usage`,
  `/resume`, `/screen` or `/help`. Typing them as a plain message works too.
- Taps on buttons answer at once; a short answer only you see (Discord's
  "Only you can see this") comes where Telegram would show a pop-up.
- Long messages come as an embed, since Discord's messages stop at 2,000
  characters.
- Other people on the server can see the linked channel and the bot's
  messages in it, though not the private threads. Settings warns when the
  server has anyone besides you and the bot.

### Discord's old webhook

Before the bot, Discord could only be told about requests through a channel's
webhook. A webhook set up then keeps working and shows in Settings under
**Discord webhook**, with **Remove**. While the Discord bot is linked and can
send, the webhook stays quiet, so nothing comes twice; while the bot's chat
won't take its messages (the bot blocked, or a permission missing), the
webhook speaks again. A new webhook can't be added.

## Safety

- Only the Telegram account that sent the code, in its private chat with the
  bot, is listened to. On Discord, only the account that sent the code, in
  the channel (or direct message) it was sent in and that channel's threads.
  Anyone else gets no answer, except "That code doesn't match" when they send
  something shaped like a code while a code waits. On Discord that answer
  (and the try it costs) comes only for a direct message to the bot or a
  message that mentions it: a wrong code written in a server channel without
  mentioning the bot gets no answer and costs no try.
- Every button carries a number for this run of Openbar. A tap on a message
  from before a restart does nothing, and taps sent while nothing listened
  (Openbar closed, Telegram switched off) are dropped when listening starts
  again, so they never act later.
- A phone answer goes the island's own way, marked as coming from the phone:
  the session's page lists it under **From your phone**, and Claude Code's
  transcript says "Denied from the phone, through Openbar." for a denial.
- On the island, a command too long to show whole, or holding hidden
  characters, can be allowed only after opening its full view. From the phone
  it can be allowed from the preview the message showed. A command Openbar
  couldn't read in full is never allowed from either.
- Bot tokens and Discord's webhook address live in the system's credential
  store. Settings exports leave the links and tokens out.

## Code

| | Mac | Windows and Linux |
| --- | --- | --- |
| Settings | `UI/Settings/PhoneApprovalsSettings.swift`, `AwayChannelsSettings.swift` | `windows/src/settings/PhoneSettings.tsx`, `BotChannel.tsx`, `AwayChannels.tsx` |
| Events, gate, Telegram messages, cards | `Services/PhoneApprovals/PhoneApprovalsSupport.swift` | `windows/src-tauri/src/phone/messages.rs` |
| Telegram bridge, commands, cards | `Services/PhoneApprovals/TelegramBridge.swift` | `windows/src-tauri/src/phone/bridge.rs` |
| A thread's steps on the way: their lines and messages | `PhoneSteps` (in `PhoneApprovalsSupport.swift`) | `windows/src-tauri/src/phone/steps.rs` |
| The channel a bridge runs on (keys, token, link) | `Services/PhoneApprovals/PhoneChannel.swift`, `PhoneTransport.swift` | `windows/src-tauri/src/phone/channel.rs` |
| Bot API calls, uploads, downloads | `Services/PhoneApprovals/TelegramAPI.swift` | `windows/src-tauri/src/phone/telegram.rs`, `http.rs` |
| Discord's bot: Telegram's calls as Discord REST and Gateway | `Services/PhoneApprovals/DiscordAPI.swift`, `DiscordDialect.swift` | `windows/src-tauri/src/phone/discord/` |
| Discord's old webhook | `Services/PhoneApprovals/AwayChannels.swift`, `AwayNotifier.swift` | `windows/src-tauri/src/phone/channels.rs`, `notifier.rs` |
| A session's figure for its thread | `NotchClawdSprite` (in `TelegramBridge.swift`) | `windows/src/sessions/phoneFigure.ts` |
| The hint about pictures an agent gets | `Services/ClaudeSessions/PhoneHint.swift` | `windows/src-tauri/src/sessions/phone_hint.rs` |
| `/diff`, and the files an agent links | `Services/PhoneApprovals/PhoneFiles.swift` | `windows/src-tauri/src/phone/diff.rs`, `files.rs` |
| The steps of finishing a session's work | `Services/PhoneApprovals/PhoneFinishing.swift` | `windows/src-tauri/src/phone/finishing.rs` |
| Voice notes: the Ogg/Opus file read and heard | `Services/PhoneApprovals/PhoneVoice.swift`, `PhoneVoiceHearing.swift` | `windows/src-tauri/src/phone/voice.rs`, `windows/src-tauri/src/voice/` |
| `/mode`, `/compact`, `/usage`, `/resume` | `Services/PhoneApprovals/PhoneControlSupport.swift` | `windows/src-tauri/src/phone/control.rs` |

The bridge is one piece of code per platform for both bots: Discord's
transport takes the same Bot API calls Telegram's does and turns them into
Discord's. Both platforms check their messages, cards and channel payloads
against the same cases, `windows/src-tauri/src/phone/phone_cases.json`,
Discord's translation against `discord_cases.json` beside it, and the
session-control commands against `control_cases.json`.

## Testing without the real services

`OPENBAR_TELEGRAM_API` points the apps at a stand-in Bot API (for example
`http://127.0.0.1:8793`). Development builds also read a stand-in bot's token
from `OPENBAR_TELEGRAM_TEST_TOKEN`, and Discord's webhook address from
`OPENBAR_PHONE_TEST_SECRETS` (JSON keyed by channel, such as
`{"discord":{"url":"http://127.0.0.1:8793/discord"}}`), so a test copy never
touches the keychain. For the Discord bot, development builds read
`OPENBAR_DISCORD_API` (a stand-in REST API, for example
`http://127.0.0.1:8794/api/v10`), `OPENBAR_DISCORD_GATEWAY` (its Gateway, which
may be a plain `ws://` address) and `OPENBAR_DISCORD_TEST_TOKEN`. The end-to-end runs used real Claude Code and Codex
against local model stand-ins, never a real account.
