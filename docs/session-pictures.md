# Pictures between you and a session

A screenshot goes from its preview straight to the session you pick, with your marks on it. A picture the agent made shows on its session's page, as a picture (#659). Both work the same on the Mac, Windows and Linux.

## Send to session

Take a screenshot and press **Send to session**, the first button of its preview. The preview grows downward: the picture stays where it is, and under it are a field for a few words, the same microphone as in the reply box, and the sessions that can take a reply, newest work first.

- One session is picked in advance: the one whose page was open, else the one the captured window belongs to, else the one last at work.
- Type to filter by name, project or agent, move with the arrow keys, and press Enter to send. Escape closes the list.
- A session that waits for a permission says so and keeps the picture, so nothing has to be taken again. One on an SSH host or in a container is greyed out: **Takes text only**.
- **Add another screenshot** takes one more to go with it, up to five. A capture you call off brings the message back as it was.
- **New session with this picture**, the last entry, opens New session with the picture, your words and the last project filled in. A session started at a later time can't take pictures, so **Start at…** is missing there.
- The preview says "Sent to checkout-fix" and closes. When the message can't be sent it stays, with the reason under the field. If the preview was closed meanwhile, a notice says how it went.

The button is missing when Sessions is off, and when there is neither a session to send to nor an agent to start.

### Which session a window belongs to

Openbar looks at the captured window once, as the screenshot is taken:

1. the session that started the window's app;
2. the session whose server the window shows. The [Running section](session-running.md) knows which session listens on which port. The page's address comes from the browser's address bar where Openbar may read it, else from the local ports the app is connected to;
3. the session whose project, folder or name is in the window's title, as editors and terminals write it;
4. the session that runs in the window's app: its own terminal, or the editor whose terminal it is in.

On Linux the address is never read, so only an open connection shows whose page it is. A dev server that reloads its page by itself (Vite, Next.js) keeps one; a plain file server closes it a few seconds after the page has loaded, and then only the title is left to go by.

When two sessions fit equally, the one last at work is picked. Nothing is asked of the network and no permission is asked for: on the Mac the address bar is read only when Openbar already has Accessibility.

### Drawing

On the Mac, **Draw on the picture** opens the screenshot editor, and **Send to session** there brings the picture back with the marks. On Windows and Linux the preview has a pen, an arrow, a box and a number that counts up, in one color with a thin outline that shows on light and dark. Ctrl+Z takes the last mark back and Escape leaves the drawing. The marks are drawn into the picture that is sent, in its full size. The screenshot itself stays as it was.

### What each agent receives

| Agent | What it gets |
|---|---|
| Claude Code, Codex | the picture itself |
| Agents that take only words | the file's path after the words |
| Sessions in WSL on Windows | the picture, by its path inside WSL (`/mnt/c/…`) |
| Sessions on an SSH host or in a container | nothing; the list says so |

A picture in an ordinary reply goes the same way (#655).

## The agent's pictures

When a turn ends, the pictures it made are in a row on the session's page, under the [Handoff](session-handoff.md) chips. They are the ones [the phone gets](away-notifications.md#pictures): image files the turn's replies name and those its shell commands made, PNG, JPEG, GIF and WebP, up to four a turn and 10 MB each, none twice. Hidden files and names that look like a secret are left out.

- The first time the page is opened on them, as from the notice, it scrolls down to them by itself.
- A click opens one large, with **Open**, **Copy**, **Show in Finder** (or in folder) and **Reply about this**. The left and right arrow keys go through the turn's pictures.
- **Reply about this** puts the picture in the reply box. Click it there to draw on it, or on Windows and Linux draw first and then reply.
- Two pictures of one size whose names say before and after, such as `cart-before.png` and `cart-after.png`, can be laid on top of each other with a slider.
- The notice when the turn ends shows the first one, when it can be read within 0.7 seconds.
- When the agent writes over a file later, its picture says that the file has changed since the turn ended. One that is gone, or isn't a picture, says that it can't be shown.
- A GIF plays only while it is on the screen, and never with reduced motion.

With **Show previews** off, the page shows none and nothing is read. Sessions on a host or in a container show none either.

## Where the code is

| | Mac | Windows and Linux |
|---|---|---|
| The list under the preview | `ScreenshotSendModel.swift`, `ScreenshotSendPanel.swift` | `screenshot-preview/SendPanel.tsx` |
| Who is listed and picked | `SessionSendTargets.swift` | `sessions/sendTargets.ts` |
| Which session a window belongs to | `ScreenshotOrigin.swift` | `capture/origin.rs` |
| Drawing | `ScreenshotEditorController.swift` | `screenshot-preview/Drawing.tsx`, `marks.ts` |
| The agent's pictures | `SessionPictures.swift`, `NotchSessionPictures.swift` | `sessions/pictures.rs`, `sessions/TurnPictures.tsx`, `PictureView.tsx` |

`capture/origin_cases.json` and `phone/phone_cases.json` hold the cases both sides test.
