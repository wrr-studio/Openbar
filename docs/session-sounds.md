# Session event sounds

Settings → Sessions → Sounds offers a separate choice for permission requests,
questions, completed turns, terminal errors, plan limits, and session starts.
The three Openbar WAV sounds are identical on Windows, macOS, and Linux. The
available system sounds depend on the host. `None` disables an event.

## Existing preferences

The old `waitingSoundChoice` is read for both permission requests and questions.
The old `waitingSound: false` makes both silent. The other four events start
silent for existing installations, and session starts are also silent on new
installations. New per-event settings take precedence when present. Migration
is read-through: the old keys stay untouched, and a settings file is not
rewritten just because Openbar was upgraded. Volume defaults to 100%.

## Event source and suppression

The established session snapshot service supplies parent session rows. A
permission or question is identified by the request ID and waiting phase;
completed turns and terminal failures come from the integrations' turn status.
Plan limits require an agent-reported limit status. A failed tool inside an
active turn is not a terminal error. An unknown terminal cause is left
unclassified. Codex and Claude status data determine which events can be
classified; when an agent gives no structured limit reason, Openbar does not
guess from arbitrary output text. Agents reported through hooks (Gemini,
Copilot and the others) give finished turns on every platform, but neither
session starts nor errors.

A prompt can be heard from the terminal's record a moment before the hook
names it. Either name keeps its sound when the burst plays.

Existing focused session checks apply to every event. On the island, the
session page must show the relevant session. For a terminal, its own tab or
pane must be focused. A visible unrelated Openbar window or another session's
terminal does not silence it. Repeated snapshots have no new event identity.
The first snapshot establishes a baseline so restored sessions stay quiet.
Sounds arriving within one second share one audio notification, with plan
limits and errors taking priority. Session details remain visible as usual.

The island context menu provides one hour and next local midnight mute options,
plus early unmute. The expiration is saved as an epoch timestamp, checked when
an event arrives, and survives restarts, sleep, and wall-clock changes without
a polling timer. Preview uses the selected volume and remains available while
temporarily muted.

## Playback

- Windows uses a dedicated WinRT MediaPlayer with a per-player volume. It does
  not change the master volume or other applications. System WAV sounds are
  read from the Windows Media folder.
- macOS uses a dedicated NSSound with per-instance volume. System sound files
  available on the Mac can be selected.
- Linux uses the existing desktop audio tools. PulseAudio (`paplay`), PipeWire
  (`pw-play`), and ffplay receive a per-stream volume. ALSA (`aplay`) receives
  a software-scaled WAV. The app tries another available player if one fails
  immediately. Without a usable audio device or player, playback fails quietly
  and session updates continue. Some theme sounds require an Ogg-capable
  player; unavailable selections fall back to the Openbar chime.

Windows verification can be performed locally. macOS and Linux builds and
live agent/audio-device behavior require those operating systems; a Windows
build cannot establish their runtime behavior.

## Custom sound packs

Open **Settings → Sessions → Sounds → Import sound pack…** and choose a folder or a ZIP file. Openbar copies the sounds into its app data folder. You can move or delete the original pack after importing it.

After importing, choose **Apply sounds** to apply every event mapped by the pack, or keep your current choices and select the pack in individual event pickers. Use the play button to preview an event at the session sound volume. **Remove pack** resets events using that pack. **Restore default sounds** restores the Openbar chime for permission requests and questions and silence for the other four events. Volume, temporary mute, and installed packs are preserved when you restore defaults.

### Pack format

Place `openbar-sounds.json` at the root of your folder or ZIP. The [Retro example](examples/session-sounds-retro.zip) is a ready-to-import pack with three short PCM WAV files.

```json
{
  "name": "Retro",
  "author": "Openbar",
  "sounds": {
    "permission": "ask.wav",
    "question": "ask.wav",
    "finished": "done.wav",
    "error": "oops.wav",
    "limit": "oops.wav",
    "started": "done.wav"
  }
}
```

`author` is optional. Include at least one of the six event keys. Applying a pack leaves choices for omitted events as they are. WAV paths are relative to the pack root, use `/` as the separator and must match the file names exactly. A folder without a manifest uses the folder name and looks for WAV files named after the events, such as `permission.wav` and `finished.wav`, in the root. ZIPs always require a manifest.

- Use uncompressed PCM WAV audio (8-, 16-, 24-, or 32-bit integer samples). Each sound can be up to 2 MB and 10 seconds long.
- A pack can contain at most 20 files, including its manifest, and 10 MB of uncompressed data. Use MB as 1,000,000 bytes. ZIP files can be up to 12 MB including archive overhead.
- Use UTF-8 filenames. Absolute paths, `..` path components, symbolic links, and other special files are rejected. For ZIP compression, use Store or Deflate.

The same pack generates the same `pack:<id>/<event>` choice on macOS, Windows, and Linux. Import it on another computer to use the same choices with a copied settings file.
