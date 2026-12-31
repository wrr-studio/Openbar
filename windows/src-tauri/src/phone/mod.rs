// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Notifications away from the computer (#214): Settings › Phone.
//! Telegram's bot and Discord's (#497), each a bridge of its own, and
//! Discord's webhook, on Windows and Linux; elsewhere the section says it
//! is not available and nothing here runs.

pub mod answers;
// Runs on Windows and Linux; elsewhere it is built for its tests.
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod bridge;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod channel;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod channels;
pub mod control;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod diff;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod discord;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod files;
#[cfg(any(windows, target_os = "linux"))]
pub(crate) mod http;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod messages;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod notifier;
#[cfg(any(windows, target_os = "linux"))]
pub(crate) mod secret;
#[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
pub mod steps;
#[cfg(any(windows, target_os = "linux"))]
mod telegram;
/// Voice notes from the phone, as sound for the speech model.
pub mod voice;

use std::collections::HashMap;
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex, OnceLock};

use serde_json::Value;
use tauri::{AppHandle, Wry};

use crate::sessions::models::Session;
use bridge::{Bridge, Status};
use channel::Channel;
use channels::{ChannelSettings, Kind, Secret};
use notifier::{AwayStatus, Notifier};

/// Telegram's bridge.
static BRIDGE: OnceLock<Arc<Bridge>> = OnceLock::new();
/// Discord's bot's bridge (#497).
static DISCORD: OnceLock<Arc<Bridge>> = OnceLock::new();
static NOTIFIER: OnceLock<Arc<Notifier>> = OnceLock::new();
/// The prefs as they last were, also before the bridges start.
static PREFS: Mutex<Option<Value>> = Mutex::new(None);

fn bridge_of(channel: Channel) -> Option<&'static Arc<Bridge>> {
    match channel {
        Channel::Telegram => BRIDGE.get(),
        Channel::Discord => DISCORD.get(),
    }
}

/// A step of finishing a checkout's work was taken, here or in the island
/// (#618): the buttons about the step before go.
pub fn finish_changed() {
    for bridge in Channel::ALL.into_iter().filter_map(bridge_of) {
        bridge.finish_changed();
    }
}

/// What the Discord bot's thread that has or had this name is called now.
/// Blocks while Discord is asked.
#[cfg(any(windows, target_os = "linux"))]
pub fn discord_thread_now(name: &str) -> bridge::NamedThread {
    DISCORD
        .get()
        .map_or(bridge::NamedThread::Unknown, |bridge| {
            bridge.thread_now(name)
        })
}

/// The sessions' figures asked of the island, by number, waiting for its drawing.
fn figures() -> &'static Mutex<HashMap<u64, Sender<Vec<u8>>>> {
    static FIGURES: OnceLock<Mutex<HashMap<u64, Sender<Vec<u8>>>>> = OnceLock::new();
    FIGURES.get_or_init(Default::default)
}

/// The island's drawing of a session's figure (`phone://figure`), as a PNG.
#[tauri::command]
pub fn phone_figure(id: u64, png: Vec<u8>) {
    if let Some(waiting) = figures().lock().unwrap().remove(&id) {
        let _ = waiting.send(png);
    }
}

/// The sessions as the island now shows them.
pub fn publish(sessions: &[Session]) {
    for bridge in [BRIDGE.get(), DISCORD.get()].into_iter().flatten() {
        bridge.publish(sessions);
    }
    if let Some(notifier) = NOTIFIER.get() {
        notifier.publish(sessions);
    }
}

/// Prefs changed (`/sessions/phone*`, `/sessions/discord*`,
/// `/sessions/awayChannels`, quiet hours).
pub fn apply(value: &Value) {
    *PREFS.lock().unwrap() = Some(value.clone());
    for channel in Channel::ALL {
        if let Some(bridge) = bridge_of(channel) {
            bridge.set_settings(channel.settings(value));
        }
    }
    if let Some(notifier) = NOTIFIER.get() {
        notifier.set_prefs(
            ChannelSettings::from_prefs(value),
            Channel::Telegram.settings(value),
        );
    }
}

#[cfg(any(windows, target_os = "linux"))]
mod host {
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::sync::mpsc;
    use std::time::Duration;

    use tauri::{AppHandle, Emitter, Manager, Wry};

    use serde_json::json;

    use super::bridge::{
        Host, ModeChange, ModeSwitch, ModelChange, ModelSwitch, ShotFailure, Status, Stored,
        VoiceFailure,
    };
    use super::channel::Channel;
    use super::channels::{self, Kind};
    use super::control;
    use super::notifier::{self, AwayStatus};
    use super::secret;
    use crate::sessions::background::{NewSessionModel, RecentFolder};
    use crate::sessions::finish;
    use crate::sessions::hook_message::Decision;
    use crate::sessions::models::{Provider, Session};
    use crate::sessions::service::Shared;

    /// How long the island has to draw a figure; without it the message goes on its own.
    const FIGURE_WAIT: Duration = Duration::from_secs(3);
    /// A screenshot's long side at most, in pixels.
    const SCREEN_SIDE: u32 = 2560;

    pub struct AppHost {
        pub app: AppHandle<Wry>,
        pub identifier: String,
        /// The bot this host's bridge speaks through.
        pub channel: Channel,
        pub store: Option<PathBuf>,
        #[cfg(target_os = "linux")]
        pub seen: system::Seen,
    }

    /// What Linux says of the session costs a few D-Bus calls (and Do Not
    /// Disturb a `gsettings`), and both bridges ask on every look: a
    /// reading holds for a moment. The same readings as `session_quiet`.
    #[cfg(target_os = "linux")]
    pub mod system {
        use std::sync::Mutex;
        use std::time::{Duration, Instant};

        const FRESH: Duration = Duration::from_secs(2);

        #[derive(Default)]
        pub struct Seen {
            locked: Mutex<Option<(Instant, bool)>>,
            dnd: Mutex<Option<(Instant, Option<bool>)>>,
            idle: Mutex<Option<(Instant, f64)>>,
        }

        fn kept<T: Copy>(slot: &Mutex<Option<(Instant, T)>>, read: impl FnOnce() -> T) -> T {
            let mut slot = slot.lock().unwrap();
            if let Some((at, value)) = *slot
                && at.elapsed() < FRESH
            {
                return value;
            }
            let value = read();
            *slot = Some((Instant::now(), value));
            value
        }

        impl Seen {
            pub fn locked(&self) -> bool {
                kept(&self.locked, crate::linux::session_lock::locked_now)
            }
            /// Read only where quiet hours count Do Not Disturb.
            pub fn dnd(&self) -> Option<bool> {
                kept(&self.dnd, crate::linux::session_lock::do_not_disturb)
            }
            pub fn idle(&self) -> f64 {
                kept(&self.idle, || {
                    crate::session_lock::session_idle_seconds().unwrap_or(0.0)
                })
            }
        }
    }

    impl AppHost {
        fn answer(
            &self,
            session: &str,
            request: &str,
            decision: Decision,
            revision: Option<&str>,
        ) -> bool {
            self.app
                .try_state::<Shared>()
                .is_some_and(|s| s.phone_decide(session, request, decision, revision))
        }

        fn away_locked(&self) -> bool {
            #[cfg(windows)]
            return crate::session_lock::screen_away();
            #[cfg(target_os = "linux")]
            return self.seen.locked();
        }

        fn away_idle(&self) -> f64 {
            #[cfg(windows)]
            return crate::session_lock::session_idle_seconds().unwrap_or(0.0);
            #[cfg(target_os = "linux")]
            return self.seen.idle();
        }

        fn do_not_disturb(&self) -> Option<bool> {
            #[cfg(windows)]
            return crate::session_quiet::read().dnd;
            #[cfg(target_os = "linux")]
            return self.seen.dnd();
        }
    }

    /// A picture made smaller to fit `side` on its long side; one that fits
    /// stays as it is. None for pixels that don't make the picture.
    pub(super) fn fit(
        rgba: Vec<u8>,
        width: u32,
        height: u32,
        side: u32,
    ) -> Option<(Vec<u8>, u32, u32)> {
        let long = width.max(height);
        if long <= side {
            return Some((rgba, width, height));
        }
        let scaled = |n: u32| {
            ((u64::from(n) * u64::from(side) + u64::from(long) / 2) / u64::from(long)).max(1) as u32
        };
        let (w, h) = (scaled(width), scaled(height));
        let picture = image::RgbaImage::from_raw(width, height, rgba)?;
        let small = image::imageops::resize(&picture, w, h, image::imageops::FilterType::Triangle);
        Some((small.into_raw(), w, h))
    }

    /// The screen the pointer is on, as a PNG, small enough for Telegram.
    /// Nothing of it is kept on the computer.
    fn screenshot() -> Option<Vec<u8>> {
        let (monitor, rect) = crate::capture::monitor_under_cursor()?;
        let frame = crate::capture::snapshot::take(monitor, rect).ok()?;
        let (rgba, width, height) = fit(frame.rgba, frame.width, frame.height, SCREEN_SIDE)?;
        crate::shell::encode_png(&rgba, width, height)
    }

    /// Why the screen's picture wasn't taken: on Wayland, maybe no tool to take it.
    fn no_screenshot() -> ShotFailure {
        #[cfg(target_os = "linux")]
        if crate::linux::screen::wayland_tool_missing() {
            return ShotFailure::NoTool;
        }
        ShotFailure::Failed
    }

    fn qr_svg(text: &str) -> Option<String> {
        let code = qrcode::QrCode::new(text.as_bytes()).ok()?;
        Some(
            code.render::<qrcode::render::svg::Color>()
                .min_dimensions(200, 200)
                .dark_color(qrcode::render::svg::Color("#000000"))
                .light_color(qrcode::render::svg::Color("#ffffff"))
                .build(),
        )
    }

    fn minute_now() -> u32 {
        use chrono::Timelike;
        let now = chrono::Local::now();
        now.hour() * 60 + now.minute()
    }

    fn weekday_now() -> u32 {
        use chrono::Datelike;
        chrono::Local::now().weekday().num_days_from_sunday()
    }

    /// The computer's name, as the person knows it.
    fn computer_name() -> String {
        #[cfg(windows)]
        let name = std::env::var("COMPUTERNAME").ok();
        #[cfg(target_os = "linux")]
        let name = {
            let mut buffer = [0u8; 256];
            let read = unsafe { libc::gethostname(buffer.as_mut_ptr().cast(), buffer.len()) } == 0;
            read.then(|| {
                let end = buffer.iter().position(|b| *b == 0).unwrap_or(buffer.len());
                String::from_utf8_lossy(&buffer[..end]).into_owned()
            })
        };
        name.map(|n| n.trim().to_owned())
            .filter(|n| !n.is_empty())
            .unwrap_or_else(|| {
                if cfg!(windows) {
                    "this PC".into()
                } else {
                    "this computer".into()
                }
            })
    }

    impl AppHost {
        fn shared(&self) -> Option<&Shared> {
            self.app.try_state::<Shared>().map(|s| s.inner())
        }
    }

    impl Host for AppHost {
        fn decide(
            &self,
            session: &str,
            request: &str,
            decision: Decision,
            revision: Option<&str>,
        ) -> bool {
            self.answer(session, request, decision, revision)
        }
        fn reply(
            &self,
            session: &str,
            text: &str,
            images: &[String],
            hide_code: bool,
        ) -> Option<&'static str> {
            match self.app.try_state::<Shared>() {
                Some(s) => s.phone_reply(session, text, images, hide_code),
                None => Some("unreachable"),
            }
        }
        fn keep_image(&self, bytes: &[u8]) -> Option<String> {
            crate::sessions::attachments::keep(bytes).ok()
        }
        /// Voice replies' speech model on this PC (src/voice), in their language.
        fn transcribe(&self, sound: &[f32]) -> Result<String, VoiceFailure> {
            let model = crate::voice::model::path(&self.app)
                .filter(|path| crate::voice::model::is_ready(path))
                .ok_or(VoiceFailure::NoModel)?;
            let prefs = super::PREFS
                .lock()
                .unwrap()
                .clone()
                .unwrap_or(serde_json::Value::Null);
            crate::voice::whisper::transcribe_within(
                &model,
                super::voice::language(&prefs),
                sound,
                super::voice::HEARING_PATIENCE,
            )
            .map_err(|_| VoiceFailure::Failed)
        }
        /// The island draws it, as the session's row shows it (phoneFigure.ts).
        fn figure(&self, session: &Session) -> Option<Vec<u8>> {
            static NEXT: AtomicU64 = AtomicU64::new(0);
            let id = NEXT.fetch_add(1, Ordering::Relaxed) + 1;
            let (tx, rx) = mpsc::channel();
            super::figures().lock().unwrap().insert(id, tx);
            let asked = self
                .app
                .emit_to(
                    crate::island::LABEL,
                    "phone://figure",
                    serde_json::json!({"id": id, "session": session.id, "provider": session.provider}),
                )
                .is_ok();
            let png = asked.then(|| rx.recv_timeout(FIGURE_WAIT).ok()).flatten();
            super::figures().lock().unwrap().remove(&id);
            png.filter(|png| png.starts_with(b"\x89PNG"))
        }
        /// The island stays out of the picture, as the Mac leaves its own
        /// windows out, where the system can leave a window out (Windows).
        /// Let go after, it is as Settings and Watch want it now, whatever
        /// they changed meanwhile.
        fn screenshot(&self) -> Result<Vec<u8>, ShotFailure> {
            crate::island::hold_out_of_captures(&self.app, true);
            // The compositor leaves it out from its next frame (also when
            // another picture or Watch has only just asked).
            std::thread::sleep(Duration::from_millis(150));
            let png = screenshot();
            crate::island::hold_out_of_captures(&self.app, false);
            png.ok_or_else(no_screenshot)
        }
        fn auto_allow(&self, session: &str) {
            let _ = self.app.emit("phone://auto-allow", session);
        }
        fn locked(&self) -> bool {
            self.away_locked()
        }
        fn idle(&self) -> f64 {
            self.away_idle()
        }
        fn minute(&self) -> u32 {
            minute_now()
        }
        fn minute_at(&self, at: f64) -> u32 {
            use chrono::Timelike;
            chrono::DateTime::from_timestamp_millis((at * 1000.0) as i64)
                .map(|t| t.with_timezone(&chrono::Local))
                .map_or_else(minute_now, |t| t.hour() * 60 + t.minute())
        }
        fn weekday(&self) -> u32 {
            weekday_now()
        }
        fn focus_on(&self) -> Option<bool> {
            self.do_not_disturb()
        }
        fn now(&self) -> f64 {
            crate::sessions::service::now()
        }
        fn computer(&self) -> String {
            computer_name()
        }
        fn changed(&self, status: &Status) {
            let _ = self.app.emit(self.channel.status_event(), status);
        }
        /// Discord's bot on, linked and able to send: its webhook keeps
        /// quiet, so nothing comes twice.
        fn sends(&self, on: bool) {
            if self.channel == Channel::Discord
                && let Some(notifier) = super::NOTIFIER.get()
            {
                notifier.hold(Kind::Discord, on);
            }
        }
        fn save(&self, stored: &Stored) {
            let Some(path) = &self.store else { return };
            if let Some(dir) = path.parent() {
                let _ = std::fs::create_dir_all(dir);
            }
            // Written whole and then put in place: the threads are kept
            // often now, and a write cut short mustn't lose the link.
            if let Ok(text) = serde_json::to_string_pretty(stored) {
                let fresh = path.with_extension("json.new");
                if std::fs::write(&fresh, text).is_ok() {
                    let _ = std::fs::rename(&fresh, path);
                }
            }
        }
        fn save_token(&self, token: Option<&str>) -> bool {
            let item = super::token_item(self.channel);
            match token {
                Some(token) => secret::write(&self.identifier, &item, token).is_ok(),
                None => secret::delete(&self.identifier, &item),
            }
        }
        fn set_enabled(&self, on: bool) {
            let app = self.app.clone();
            let patch = self.channel.enabled_patch(on);
            std::thread::spawn(move || {
                let _ = crate::prefs::save_patch(&app, patch);
            });
        }
        fn qr(&self, text: &str) -> Option<String> {
            qr_svg(text)
        }
        fn finish_status(&self, session: &str, look: finish::Look) -> Option<finish::Status> {
            crate::sessions::service::finish_status(self.shared()?, session, None, look)
        }
        fn finish_commit(
            &self,
            session: &str,
            head: &str,
            files: &[String],
            message: &str,
            branch: Option<&str>,
        ) -> Result<String, finish::Problem> {
            let service = self.shared().ok_or(finish::Problem::Working)?;
            crate::sessions::service::finish_commit(service, session, head, files, message, branch)
        }
        fn finish_open_pr(
            &self,
            session: &str,
            head: &str,
            branch: Option<&str>,
        ) -> Result<finish::Opened, finish::Problem> {
            let service = self.shared().ok_or(finish::Problem::Working)?;
            crate::sessions::service::finish_open_pr(service, session, head, branch)
        }
        fn finish_log(&self, session: &str, check: &str) -> Result<String, finish::Problem> {
            let service = self.shared().ok_or(finish::Problem::Working)?;
            crate::sessions::service::finish_log(service, session, check)
        }
        fn finish_clean_up(
            &self,
            session: &str,
            head: &str,
            anyway: bool,
        ) -> Result<(), finish::Problem> {
            let service = self.shared().ok_or(finish::Problem::Working)?;
            crate::sessions::service::finish_clean_up(service, session, head, anyway)
        }
        fn finish_keep(&self, session: &str, head: &str) -> Result<(), finish::Problem> {
            let service = self.shared().ok_or(finish::Problem::Working)?;
            crate::sessions::service::finish_keep(service, session, head)
        }
        fn stop(&self, session: &str) -> Option<&'static str> {
            match self.app.try_state::<Shared>() {
                Some(s) => s.phone_stop(session),
                None => Some("unreachable"),
            }
        }
        fn recent_folders(&self) -> Vec<RecentFolder> {
            let Some(home) = crate::hooks::installer::home_dir() else {
                return Vec::new();
            };
            crate::sessions::background::recent_folders(
                &crate::sessions::registry::homes(&home),
                &home,
            )
        }
        fn startable(&self) -> Vec<Provider> {
            self.app
                .try_state::<Shared>()
                .map(|s| s.phone_agents())
                .unwrap_or_default()
        }
        /// New session's per-folder choices live in the island's web
        /// storage, out of reach here, so the phone starts the agent with
        /// what was picked on the phone (#497), else its own defaults: in a
        /// terminal, the folder's Claude account.
        fn start(
            &self,
            folder: &RecentFolder,
            agent: Provider,
            prompt: &str,
            images: &[String],
            model: Option<&str>,
            effort: Option<&str>,
        ) -> Option<String> {
            let Some(service) = self.app.try_state::<Shared>() else {
                return Some("unavailable".into());
            };
            crate::sessions::service::phone_start(
                &service, folder, agent, prompt, images, model, effort,
            )
        }
        fn models(&self, agent: Provider, config_home: Option<&str>) -> Vec<NewSessionModel> {
            crate::sessions::service::phone_models(agent, config_home.map(str::to_owned))
        }
        fn model_change(&self, session: &str) -> Option<ModelChange> {
            self.app
                .try_state::<Shared>()
                .and_then(|s| s.phone_model_change(session))
        }
        fn model_refusal(&self, session: &str) -> Option<&'static str> {
            self.app
                .try_state::<Shared>()
                .and_then(|s| s.phone_model_refusal(session))
        }
        fn change_model(
            &self,
            session: &str,
            model: Option<&str>,
            effort: Option<&str>,
            expected: Option<&str>,
        ) -> ModelSwitch {
            match self.app.try_state::<Shared>() {
                Some(s) => s.phone_change_model(session, model, effort, expected),
                None => ModelSwitch::Refused("unreachable"),
            }
        }
        fn mode_change(&self, session: &str) -> Option<ModeChange> {
            self.app
                .try_state::<Shared>()
                .and_then(|s| s.phone_mode_change(session))
        }
        fn change_mode(&self, session: &str, mode: control::Mode) -> ModeSwitch {
            match self.app.try_state::<Shared>() {
                Some(s) => s.phone_change_mode(session, mode),
                None => ModeSwitch::Refused("unreachable"),
            }
        }
        fn compact(&self, session: &str) -> Option<&'static str> {
            match self.app.try_state::<Shared>() {
                Some(s) => s.phone_compact(session),
                None => Some("unreachable"),
            }
        }
        /// The AI section's last reading, as used or as left as it shows them.
        fn usage(&self) -> (Vec<control::UsageEntry>, bool) {
            let snapshot = self
                .app
                .try_state::<crate::agent_usage::State>()
                .map(crate::agent_usage::agents_snapshot)
                .unwrap_or_default();
            let used = self
                .app
                .try_state::<crate::prefs::Prefs>()
                .is_some_and(|p| {
                    p.get().pointer("/island/agentsLimitDisplay") == Some(&json!("used"))
                });
            (control::usage_entries(&snapshot), used)
        }
        fn reads_limits(&self) -> bool {
            self.app
                .try_state::<crate::prefs::Prefs>()
                .is_none_or(|p| crate::agent_usage::reads_limits(&p.get()))
        }
        fn utc_offset(&self) -> i64 {
            use chrono::Offset;
            i64::from(chrono::Local::now().offset().fix().local_minus_utc())
        }
        /// What Recent lists, after what the person hid or cleared there.
        fn recent(&self) -> Vec<control::RecentRow> {
            let (Some(service), Some(prefs)) = (
                self.app.try_state::<Shared>(),
                self.app.try_state::<crate::prefs::Prefs>(),
            ) else {
                return Vec::new();
            };
            let saved = prefs.get();
            let sessions = &saved["sessions"];
            if sessions["recentEnabled"] == json!(false) {
                return Vec::new();
            }
            let days = sessions["recentDays"].as_f64();
            let rows = tauri::async_runtime::block_on(crate::sessions::service::sessions_recent(
                service, prefs, days,
            ))
            .unwrap_or_default();
            control::visible_recent(
                rows,
                &sessions["recentHidden"],
                sessions["recentClearedAt"].as_f64(),
            )
        }
        fn resume(
            &self,
            key: &str,
            background: bool,
            prompt: Option<&str>,
            images: &[String],
        ) -> Option<String> {
            use crate::sessions::recent::Mode;
            let Some(service) = self.app.try_state::<Shared>() else {
                return Some("unavailable".into());
            };
            let mode = if background {
                Mode::Background
            } else {
                Mode::Terminal
            };
            crate::sessions::service::resume_recent(
                &service,
                key,
                mode,
                None,
                prompt.map(str::to_owned),
                images,
            )
        }
    }

    impl notifier::Host for AppHost {
        fn locked(&self) -> bool {
            self.away_locked()
        }
        fn idle(&self) -> f64 {
            self.away_idle()
        }
        fn minute(&self) -> u32 {
            minute_now()
        }
        fn weekday(&self) -> u32 {
            weekday_now()
        }
        fn focus_on(&self) -> Option<bool> {
            self.do_not_disturb()
        }
        fn now(&self) -> f64 {
            crate::sessions::service::now()
        }
        fn keep_secret(&self, kind: Kind, text: Option<&str>) -> Result<(), String> {
            let name = kind.secret_name();
            let label = kind.secret_label();
            let item = secret::Item {
                name: &name,
                label: &label,
            };
            let Some(text) = text else {
                secret::delete(&self.identifier, &item);
                return Ok(());
            };
            secret::write(&self.identifier, &item, text).map_err(|failure| {
                match failure {
                    secret::Failure::NoKeyring => channels::NO_KEYRING,
                    secret::Failure::Failed => channels::STORE_FAILED,
                }
                .to_owned()
            })
        }
        fn changed(&self, status: &AwayStatus) {
            let _ = self.app.emit("away://status", status);
        }
    }
}

#[cfg(all(test, any(windows, target_os = "linux")))]
mod tests {
    #[test]
    fn a_screenshot_is_made_small_enough_for_telegram() {
        // Fits already: as it was.
        let (rgba, w, h) = super::host::fit(vec![9; 4 * 4 * 3], 4, 3, 2560).unwrap();
        assert_eq!((rgba.len(), w, h), (48, 4, 3));
        // A 5K screen: its long side at 2560, its shape kept.
        let (rgba, w, h) = super::host::fit(vec![200; 5120 * 2880 * 4], 5120, 2880, 2560).unwrap();
        assert_eq!((w, h), (2560, 1440));
        assert_eq!(rgba.len(), 2560 * 1440 * 4);
        assert_eq!(&rgba[..4], &[200, 200, 200, 200]);
        // A tall one keeps at least a pixel across.
        let (_, w, h) = super::host::fit(vec![0; 2 * 6000 * 4], 2, 6000, 2560).unwrap();
        assert_eq!((w, h), (1, 2560));
        // Pixels that don't make the picture.
        assert!(super::host::fit(vec![0; 3], 4000, 3000, 2560).is_none());
    }
}

/// A bot's token in the secret store.
#[cfg(any(windows, target_os = "linux"))]
fn token_item(channel: Channel) -> secret::Item<'static> {
    match channel {
        Channel::Telegram => secret::TELEGRAM,
        Channel::Discord => secret::Item {
            name: channel.secret_name(),
            label: channel.secret_label(),
        },
    }
}

/// Development builds only: a stand-in bot's token for tests against a
/// stand-in Bot API (`OPENBAR_TELEGRAM_TEST_TOKEN`) or Discord
/// (`OPENBAR_DISCORD_TEST_TOKEN`), which never reaches the secret store.
#[cfg(any(windows, target_os = "linux"))]
fn stand_in_token(channel: Channel) -> Option<String> {
    if !cfg!(debug_assertions) {
        return None;
    }
    let name = match channel {
        Channel::Telegram => "OPENBAR_TELEGRAM_TEST_TOKEN",
        Channel::Discord => "OPENBAR_DISCORD_TEST_TOKEN",
    };
    std::env::var(name)
        .ok()
        .map(|t| t.trim().to_owned())
        .filter(|t| channel.valid_token(t))
}

/// Development builds only: stand-in channels for tests, keyed by kind,
/// never the secret store.
#[cfg(any(windows, target_os = "linux"))]
fn stand_in_secrets() -> Option<std::collections::HashMap<Kind, Secret>> {
    if !cfg!(debug_assertions) {
        return None;
    }
    let text = std::env::var("OPENBAR_PHONE_TEST_SECRETS").ok()?;
    let json = serde_json::from_str::<Value>(&text).ok()?;
    Some(
        json.as_object()?
            .iter()
            .filter_map(|(key, value)| {
                Some((
                    Kind::from_name(key)?,
                    serde_json::from_value(value.clone()).ok()?,
                ))
            })
            .collect(),
    )
}

/// Starts with the app, once the sessions and the prefs are there. The
/// secrets are read after: the keyring may ask the person first.
pub fn start(app: AppHandle<Wry>) {
    #[cfg(any(windows, target_os = "linux"))]
    {
        use tauri::Manager;
        let identifier = app.config().identifier.clone();
        let data = app.path().app_data_dir().ok();
        let prefs = PREFS.lock().unwrap().clone().unwrap_or(Value::Null);
        let channels = ChannelSettings::from_prefs(&prefs);
        // A bridge for each bot, each with its own file, token, prefs and status.
        let made: Vec<(Channel, Arc<host::AppHost>, Arc<Bridge>)> = Channel::ALL
            .into_iter()
            .map(|channel| {
                let store = data.as_ref().map(|d| d.join(channel.store()));
                let stored: bridge::Stored = store
                    .as_ref()
                    .and_then(|p| std::fs::read_to_string(p).ok())
                    .and_then(|t| serde_json::from_str(&t).ok())
                    .unwrap_or_default();
                let host = Arc::new(host::AppHost {
                    app: app.clone(),
                    identifier: identifier.clone(),
                    channel,
                    store,
                    #[cfg(target_os = "linux")]
                    seen: Default::default(),
                });
                let api: Arc<dyn bridge::Api> = match channel {
                    Channel::Telegram => Arc::new(telegram::Telegram),
                    Channel::Discord => Arc::new(discord::Discord::live()),
                };
                let bridge = Bridge::for_channel(
                    channel,
                    host.clone(),
                    api,
                    stored,
                    None,
                    channel.settings(&prefs),
                );
                (channel, host, bridge)
            })
            .collect();
        let telegram_host = made[0].1.clone();
        let notifier = Notifier::new(
            telegram_host,
            Arc::new(http::Live),
            Channel::Telegram.settings(&prefs),
            channels,
        );
        if NOTIFIER.set(notifier.clone()).is_err()
            || BRIDGE.set(made[0].2.clone()).is_err()
            || DISCORD.set(made[1].2.clone()).is_err()
        {
            return;
        }
        notifier.start();
        for (_, _, bridge) in &made {
            bridge.start();
        }
        let bridges: Vec<(Channel, Arc<Bridge>)> =
            made.into_iter().map(|(c, _, b)| (c, b)).collect();
        std::thread::Builder::new()
            .name("phone-secrets".into())
            .spawn(move || {
                let tokens: Vec<Option<String>> =
                    bridges.iter().map(|(c, _)| stand_in_token(*c)).collect();
                let secrets = stand_in_secrets();
                // What the store is asked for, in one go: the bots' tokens, then the channels.
                let names: Vec<(Kind, String, String)> = Kind::ALL
                    .into_iter()
                    .map(|kind| (kind, kind.secret_name(), kind.secret_label()))
                    .collect();
                let mut items = Vec::new();
                for ((channel, _), token) in bridges.iter().zip(&tokens) {
                    if token.is_none() {
                        items.push(token_item(*channel));
                    }
                }
                if secrets.is_none() {
                    items.extend(
                        names
                            .iter()
                            .map(|(_, name, label)| secret::Item { name, label }),
                    );
                }
                let mut read = secret::read_all(&identifier, &items).into_iter();
                for ((_, bridge), token) in bridges.iter().zip(tokens) {
                    let token = match token {
                        Some(token) => Some(token),
                        None => read.next().flatten(),
                    };
                    bridge.token_loaded(token);
                }
                let secrets = secrets.unwrap_or_else(|| {
                    names
                        .iter()
                        .zip(read)
                        .filter_map(|((kind, _, _), text)| Some((*kind, Secret::decode(&text?)?)))
                        .collect()
                });
                notifier.secrets_loaded(secrets);
            })
            .ok();
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    let _ = app;
}

/// The bridge a command names (`channel`: "telegram", the default an
/// older Settings sends, or "discord").
fn named(channel: Option<String>) -> Option<Arc<Bridge>> {
    bridge_of(Channel::from_name(channel.as_deref())?).cloned()
}

/// Runs a step that calls the network or the secret store off the async
/// runtime, where blocking calls must not run.
async fn blocking(
    channel: Option<String>,
    step: impl FnOnce(&Bridge) -> Status + Send + 'static,
) -> Status {
    let Some(bridge) = named(channel) else {
        return Status::default();
    };
    tauri::async_runtime::spawn_blocking(move || step(&bridge))
        .await
        .unwrap_or_default()
}

#[tauri::command]
pub fn phone_status(channel: Option<String>) -> Status {
    named(channel).map(|b| b.status()).unwrap_or_default()
}

/// Settings › Phone's Threaded Mode hint asks again while it shows (#688).
#[tauri::command]
pub async fn phone_check_threads(channel: Option<String>) -> Status {
    blocking(channel, |b| {
        b.check_threads_for_settings();
        b.status()
    })
    .await
}

#[tauri::command]
pub async fn phone_use_token(token: String, channel: Option<String>) -> Status {
    blocking(channel, move |b| b.use_token(&token)).await
}

#[tauri::command]
pub async fn phone_start_link(channel: Option<String>) -> Status {
    blocking(channel, |b| b.start_linking()).await
}

#[tauri::command]
pub async fn phone_cancel_link(channel: Option<String>) -> Status {
    blocking(channel, |b| b.cancel_linking()).await
}

#[tauri::command]
pub async fn phone_unlink(channel: Option<String>) -> Status {
    blocking(channel, |b| b.unlink()).await
}

#[tauri::command]
pub fn phone_test(channel: Option<String>) {
    if let Some(bridge) = named(channel) {
        bridge.send_test();
    }
}

// MARK: The other channels

/// Every channel, added or not (Discord, for now the only one): whether
/// its address is kept, what went wrong last, and whether it is busy.
#[tauri::command]
pub fn away_status() -> AwayStatus {
    NOTIFIER.get().map_or_else(AwayStatus::none, |n| n.status())
}

/// Deletes a channel's secret and stops it at once; Settings takes it out
/// of the prefs itself.
#[tauri::command]
pub async fn away_remove(kind: String) -> AwayStatus {
    let (Some(kind), Some(notifier)) = (Kind::from_name(&kind), NOTIFIER.get().cloned()) else {
        return away_status();
    };
    tauri::async_runtime::spawn_blocking(move || notifier.remove(kind))
        .await
        .unwrap_or_else(|_| away_status())
}

/// A test notification; how it went comes with `away://status`.
#[tauri::command]
pub fn away_test(kind: String) -> AwayStatus {
    match (Kind::from_name(&kind), NOTIFIER.get()) {
        (Some(kind), Some(notifier)) => notifier.send_test(kind),
        _ => away_status(),
    }
}
