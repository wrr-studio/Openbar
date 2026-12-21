// SPDX-License-Identifier: GPL-3.0-or-later
import { invoke } from "@tauri-apps/api/core";
import { useEffect, useState } from "react";
import { LocateFixed, MapPin, Search } from "lucide-react";
import { sectionEnabled } from "../island/settings";
import { t, useLocale } from "../i18n";
import { placeFrom, search, type Place } from "../weather/api";
import { useSettings } from "./state";
import { Select, SubRow } from "./ui";
import "../weather/weather.css";

export function WeatherOptions() {
  useLocale();
  const settings = useSettings((s) => s.prefs.island);
  const set = useSettings((s) => s.island);
  const active = sectionEnabled(settings, "weather") && !settings.hiddenModules.includes("weather");
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<Place[]>([]);
  const [status, setStatus] = useState("");
  const [locating, setLocating] = useState(false);
  async function locate() {
    setLocating(true);
    setStatus("");
    try {
      const [latitude, longitude] = await invoke<[number, number]>("weather_location");
      const latest = useSettings.getState().prefs.island;
      if (sectionEnabled(latest, "weather") && !latest.hiddenModules.includes("weather")) {
        set("weatherPlace", JSON.stringify({ name: "Current location", latitude, longitude }));
        setQuery("");
      }
    } catch {
      setStatus(t("windows.weather.settings.locationUnavailable"));
    } finally {
      setLocating(false);
    }
  }
  useEffect(() => {
    setResults([]);
    setStatus("");
    if (!active || query.trim().length < 2) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      try {
        const places = await search(query.trim(), controller.signal);
        if (controller.signal.aborted) return;
        setResults(places);
        setStatus(places.length ? "" : t("windows.weather.settings.noCities"));
      } catch {
        if (!controller.signal.aborted) setStatus(t("windows.weather.settings.searchUnavailable"));
      }
    }, 350);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [active, query]);

  return (
    <>
      <p className="st-note">{t("windows.weather.settings.note")}</p>
      {active && (
        <>
          <SubRow
            title={t("windows.weather.settings.place")}
            caption={placeFrom(settings.weatherPlace)?.name ?? t("windows.weather.settings.chooseCity")}
          >
            <div className="weather-search">
              <Search size={16} aria-hidden />
              <input
                aria-label={t("windows.weather.settings.searchCity")}
                placeholder={t("windows.weather.settings.searchCity")}
                value={query}
                onChange={(event) => setQuery(event.target.value)}
              />
            </div>
          </SubRow>
          <div className="weather-place-actions">
            <button
              type="button"
              className="st-button weather-locate"
              disabled={locating}
              onClick={() => void locate()}
            >
              <LocateFixed size={15} aria-hidden />
              {locating ? t("windows.weather.settings.locating") : t("windows.weather.settings.useLocation")}
            </button>
          </div>
          {status && (
            <p className="st-note" role="status">
              {status}
            </p>
          )}
          <div className="weather-city-results">
            {results.map((place) => (
              <button
                key={JSON.stringify(place)}
                type="button"
                onClick={() => {
                  set("weatherPlace", JSON.stringify(place));
                  setQuery("");
                }}
              >
                <MapPin size={14} aria-hidden />
                {place.name}
              </button>
            ))}
          </div>
          <SubRow title={t("windows.weather.settings.temperature")}>
            <Select
              label={t("windows.weather.settings.temperature")}
              value={settings.weatherUnit}
              onChange={(value) => set("weatherUnit", value)}
              options={[
                { value: "system", label: t("appearance.system") },
                { value: "c", label: t("windows.weather.settings.celsius") },
                { value: "f", label: t("windows.weather.settings.fahrenheit") },
              ]}
            />
          </SubRow>
          <SubRow title={t("windows.weather.settings.timeFormat")}>
            <Select
              label={t("windows.weather.settings.timeFormat")}
              value={settings.weatherClock}
              onChange={(value) => set("weatherClock", value)}
              options={[
                { value: "system", label: t("appearance.system") },
                { value: "12", label: t("windows.weather.settings.hour12") },
                { value: "24", label: t("windows.weather.settings.hour24") },
              ]}
            />
          </SubRow>
        </>
      )}
    </>
  );
}
