// SPDX-License-Identifier: GPL-3.0-or-later
import { useEffect, useState } from "react";
import { Play, Volume2 } from "lucide-react";
import { t, tf, useLocale, type StringKey } from "../i18n";
import { bridge, type SoundChoice, type SoundPack } from "../shared/bridge";
import type { SessionPrefs } from "../shared/prefs";
import { DEFAULT_SOUND_PREFS, SOUND_EVENTS, SOUND_KEYS, soundsMuted } from "../sessions/soundPreferences";
import { Select } from "./Select";
import { useSettings } from "./state";
import { Expander, Slider, SubRow } from "./ui";
import { soundsSummary } from "./agentPages";

export const soundText = (key: string) => t(`windows.settings.sessions.sounds.${key}` as StringKey);

/** Preview bypasses temporary notification mute; it never updates session state. */
export async function previewSound(choice: string, volume: number, play = bridge.sound.play): Promise<boolean> {
  if (choice === "none" || volume <= 0) return true;
  return (await play(choice, volume)) !== false;
}

/** One expiration timer while the control is on screen. Sleep/clock changes are
 * reconciled on focus; playback always compares the actual wall clock. */
export function useSoundMute(until: number) {
  const [, refresh] = useState(0);
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const update = () => {
      clearTimeout(timer);
      refresh((value) => value + 1);
      const delay = until * 1000 - Date.now();
      if (delay > 0) timer = setTimeout(update, Math.min(delay + 10, 2147483647));
    };
    update();
    window.addEventListener("focus", update);
    document.addEventListener("visibilitychange", update);
    return () => {
      clearTimeout(timer);
      window.removeEventListener("focus", update);
      document.removeEventListener("visibilitychange", update);
    };
  }, [until]);
  return until > Date.now() / 1000;
}

export function SessionSounds({
  prefs,
  set,
}: {
  prefs: SessionPrefs;
  set: <K extends keyof SessionPrefs>(key: K, value: SessionPrefs[K]) => void;
}) {
  useLocale();
  const patch = useSettings((state) => state.patch);
  const [sounds, setSounds] = useState<SoundChoice[]>([]);
  const [packs, setPacks] = useState<SoundPack[]>([]);
  const [importOpen, setImportOpen] = useState(false);
  const [applyPack, setApplyPack] = useState<SoundPack | null>(null);
  const [busy, setBusy] = useState(false);
  const [packError, setPackError] = useState("");
  const [failure, setFailure] = useState(false);
  const muted = useSoundMute(prefs.soundMutedUntil);
  useEffect(() => {
    let active = true;
    void bridge.sound
      .list()
      .then((list) => {
        if (active) setSounds(list ?? []);
      })
      .catch(() => {});
    void bridge.sound
      .packs()
      .then((list) => {
        if (active) setPacks(list ?? []);
      })
      .catch((error: unknown) => {
        if (active) setPackError(String(error));
      });
    return () => {
      active = false;
    };
  }, []);
  const runPackAction = async (action: () => Promise<void>) => {
    setBusy(true);
    setPackError("");
    try {
      await action();
    } catch (error) {
      setPackError(String(error));
    } finally {
      setBusy(false);
    }
  };
  const importPack = (folder: boolean) => {
    setImportOpen(false);
    void runPackAction(async () => {
      const pack = await bridge.sound.importPack(folder);
      if (!pack) return;
      setPacks((current) =>
        [...current.filter(({ id }) => id !== pack.id), pack].sort(
          (a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id),
        ),
      );
      setApplyPack(pack);
    });
  };
  const removePack = (pack: SoundPack) =>
    void runPackAction(async () => {
      if (
        SOUND_EVENTS.some((event) =>
          useSettings.getState().prefs.sessions[SOUND_KEYS[event]].startsWith(`pack:${pack.id}/`),
        )
      ) {
        await bridge.sound.stopSession();
      }
      await bridge.sound.removePack(pack.id);
      setPacks((current) => current.filter(({ id }) => id !== pack.id));
      setApplyPack((current) => (current?.id === pack.id ? null : current));
    });
  const options = [
    { value: "none", label: soundText("none") },
    { value: "", label: soundText("chime") },
    { value: "openbar:soft", label: soundText("soft") },
    { value: "openbar:alert", label: soundText("alert") },
  ];
  const mutedNow = muted && soundsMuted(prefs);
  return (
    <Expander
      icon={Volume2}
      title={soundText("title")}
      state={
        mutedNow
          ? `${soundText("muted")} ${new Date(prefs.soundMutedUntil * 1000).toLocaleString()}`
          : soundsSummary(prefs)
      }
      section="sounds"
    >
      <section className="st-session-sounds" aria-label={soundText("title")}>
        <p className="st-note">{soundText("caption")}</p>
        <SubRow title={soundText("packs")}>
          {importOpen ? (
            <>
              <button type="button" className="st-button" onClick={() => importPack(true)}>
                {soundText("chooseFolder")}
              </button>
              <button type="button" className="st-button" onClick={() => importPack(false)}>
                {soundText("chooseZip")}
              </button>
              <button type="button" className="st-button" onClick={() => setImportOpen(false)}>
                {soundText("cancel")}
              </button>
            </>
          ) : (
            <button type="button" className="st-button" disabled={busy} onClick={() => setImportOpen(true)}>
              {soundText("importPack")}
            </button>
          )}
        </SubRow>
        {applyPack ? (
          <SubRow title={tf("windows.settings.sessions.sounds.applyPrompt", applyPack.name)}>
            <button
              type="button"
              className="st-button"
              disabled={busy}
              onClick={() => {
                patch({
                  sessions: Object.fromEntries(
                    applyPack.events.map((event) => [SOUND_KEYS[event], `pack:${applyPack.id}/${event}`]),
                  ),
                });
                setApplyPack(null);
              }}
            >
              {soundText("applyPack")}
            </button>
            <button type="button" className="st-button" onClick={() => setApplyPack(null)}>
              {soundText("keepChoices")}
            </button>
          </SubRow>
        ) : null}
        {packs.map((pack) => (
          <SubRow key={pack.id} title={pack.name}>
            <button type="button" className="st-button" disabled={busy} onClick={() => removePack(pack)}>
              {soundText("removePack")}
            </button>
          </SubRow>
        ))}
        {packError ? (
          <p role="alert" className="st-card-caption">
            {packError}
          </p>
        ) : null}
        {SOUND_EVENTS.map((kind) => {
          const key = SOUND_KEYS[kind];
          const choice = prefs[key];
          const eventOptions = [
            ...options,
            ...packs
              .filter((pack) => pack.events.includes(kind))
              .map((pack) => ({ value: `pack:${pack.id}/${kind}`, label: pack.name })),
            ...sounds.map((sound) => ({ value: sound.id, label: sound.name })),
          ];
          const available = eventOptions.some((option) => option.value === choice);
          const choices = available
            ? eventOptions
            : [...eventOptions, { value: choice, label: `${choice} — ${soundText("unavailable")}` }];
          return (
            <SubRow key={kind} title={soundText(kind)}>
              <Select
                label={soundText(kind)}
                value={choice}
                options={choices}
                disabled={busy}
                onChange={(value) => set(key, value)}
              />
              <button
                type="button"
                className="st-button st-sound-preview"
                aria-label={tf("windows.settings.sessions.sounds.preview" as StringKey, soundText(kind))}
                title={tf("windows.settings.sessions.sounds.preview" as StringKey, soundText(kind))}
                disabled={busy || choice === "none" || prefs.soundVolume === 0}
                onClick={() => {
                  setFailure(false);
                  void previewSound(choice, prefs.soundVolume)
                    .then((played) => setFailure(!played))
                    .catch(() => setFailure(true));
                }}
              >
                <Play size={14} aria-hidden />
              </button>
            </SubRow>
          );
        })}
        <div className="st-row-actions">
          <button
            type="button"
            className="st-button"
            disabled={busy}
            onClick={() => {
              patch({
                sessions: Object.fromEntries(
                  SOUND_EVENTS.map((event) => {
                    const key = SOUND_KEYS[event];
                    return [key, DEFAULT_SOUND_PREFS[key]];
                  }),
                ),
              });
            }}
          >
            {soundText("restoreDefaults")}
          </button>
        </div>
        <SubRow title={soundText("volume")}>
          <Slider
            label={soundText("volume")}
            value={prefs.soundVolume}
            min={0}
            max={100}
            step={1}
            format={(value) => `${Math.round(value)}%`}
            onChange={(value) => {
              set("soundVolume", value);
              if (value === 0) void bridge.sound.stopSession();
            }}
          />
        </SubRow>
        {mutedNow ? (
          <SubRow title={soundText("muted")} caption={new Date(prefs.soundMutedUntil * 1000).toLocaleString()}>
            <button className="st-button" onClick={() => set("soundMutedUntil", 0)}>
              {soundText("unmute")}
            </button>
          </SubRow>
        ) : null}
        {failure ? (
          <p role="status" className="st-card-caption">
            {soundText("failed")}
          </p>
        ) : null}
      </section>
    </Expander>
  );
}
