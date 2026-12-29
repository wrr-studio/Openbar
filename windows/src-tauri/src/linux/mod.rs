// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! What the island does differently on Linux (X11 for now). Each file is the
//! Linux side of a module that is Windows code elsewhere, picked with
//! `cfg(target_os = "linux")` where that module hands over to it.
//!
//! Some files are not declared here: `island.rs`, `fullscreen.rs`, `ide.rs`,
//! `media.rs` and `audio.rs` are included by the modules they belong to (as
//! their `platform`, `imp`, `linux_ide`, `imp` and `engine`), since they use
//! what those modules keep private.

use x11rb::protocol::xproto::ConnectionExt as _;
use x11rb::rust_connection::RustConnection;

pub mod alacritty;
pub mod atspi;
pub mod autostart;
pub mod battery;
pub mod brightness;
pub mod command;
pub mod desktop;
pub mod discord_voice;
pub mod downloads;
pub mod files;
pub mod gtk_main;
pub mod hooks;
pub mod hosts;
pub mod ics;
pub mod image;
pub mod kitty;
pub mod kwin;
pub mod layer;
pub mod locale;
pub mod mark;
pub mod net;
pub mod net_process;
pub mod ocr;
pub mod own_window;
pub mod paths;
pub mod portal;
pub mod process;
pub mod pulse;
pub mod recorder;
pub mod room;
pub mod screen;
pub mod session_lock;
pub mod sessions;
pub mod sessions_panel;
pub mod shelf;
pub mod sound;
pub mod sqlite;
pub mod tabs;
#[cfg(test)]
pub mod testbus;
pub mod tmux;
pub mod toggles;
pub mod voice;
pub mod warp;
pub mod wezterm;
pub mod wl_clipboard;
pub mod wm;
pub mod x11;

/// What WebKit is told before it starts, from what the machine offers, as
/// (name, value). A setting the person made wins over each of these.
fn webkit_settings(
    chosen: impl Fn(&str) -> bool,
    x11: bool,
    appimage: bool,
    webkit: (u32, u32),
    nvidia: bool,
    dri3: Option<bool>,
) -> Vec<(&'static str, &'static str)> {
    let mut settings = Vec::new();
    let buffers = [
        "WEBKIT_DISABLE_DMABUF_RENDERER",
        "WEBKIT_DMABUF_RENDERER_FORCE_SHM",
        "WEBKIT_DMABUF_RENDERER_DISABLE_GBM",
    ];
    if !buffers.iter().any(|name| chosen(name)) {
        if nvidia {
            // NVIDIA cannot back WebKitGTK's GBM buffers, so draw into shared memory.
            settings.push(("WEBKIT_DMABUF_RENDERER_FORCE_SHM", "1"));
        } else if x11 && appimage && webkit < DMABUF_DRAWS_ON_X11 {
            // Elsewhere on X11 the AppImage's WebKit (2.50) leaves the island's shaped,
            // transparent window blank with its DMABUF renderer, in shared memory too
            // (Intel HD 520 under Openbox and picom): draw through the older renderer.
            settings.push(("WEBKIT_DISABLE_DMABUF_RENDERER", "1"));
        }
    }
    // Where the X server has no DRI3 (Xvfb, a VM without 3D) an older WebKit leaves the
    // island blank unless it composes in software; a newer one stops drawing if it does.
    if dri3 == Some(false)
        && webkit < DMABUF_DRAWS_ON_X11
        && !chosen("WEBKIT_DISABLE_COMPOSITING_MODE")
    {
        settings.push(("WEBKIT_DISABLE_COMPOSITING_MODE", "1"));
    }
    settings
}

/// The first WebKitGTK seen drawing the island with the DMABUF renderer on X11
/// (2.54; the AppImage's 2.50 leaves it blank). From it on, turning that renderer
/// off leaves it blank, so an AppImage that brings a newer one keeps the default,
/// and so does turning compositing off where there is no DRI3 (#539): 2.53.1
/// moved the mode without compositing onto the same buffers.
const DMABUF_DRAWS_ON_X11: (u32, u32) = (2, 54);

#[link(name = "webkit2gtk-4.1")]
unsafe extern "C" {
    fn webkit_get_major_version() -> std::ffi::c_uint;
    fn webkit_get_minor_version() -> std::ffi::c_uint;
}

/// The WebKitGTK the app runs on, as (major, minor): the AppImage brings its own.
fn webkit_version() -> (u32, u32) {
    // SAFETY: both only return numbers compiled into the library; nothing needs to be set up first.
    unsafe { (webkit_get_major_version(), webkit_get_minor_version()) }
}

/// Whether WebKit draws the pages the older way, without buffers of its own. It then puts each new
/// picture on top of the last one and never clears what a page leaves transparent: a pixel stays in
/// the window once it was drawn, and translucent ones add up to solid ones. WebKit takes a variable
/// set to `0` as not set.
fn draws_over_old(env: impl Fn(&str) -> Option<String>, webkit: (u32, u32)) -> bool {
    webkit < DMABUF_DRAWS_ON_X11
        && [
            "WEBKIT_DISABLE_DMABUF_RENDERER",
            "WEBKIT_DISABLE_COMPOSITING_MODE",
        ]
        .iter()
        .any(|name| env(name).is_some_and(|value| value != "0"))
}

/// Told to the island's page before it runs: what it draws stays in its window (`hits.ts`).
pub fn keeps_old_pixels() -> bool {
    draws_over_old(|name| std::env::var(name).ok(), webkit_version())
}

/// Whether GTK will draw through X11: the backend the person or `before_start`
/// chose, else X11 when there is no Wayland display to use.
fn on_x11(env: impl Fn(&str) -> Option<String>) -> bool {
    let set = |name: &str| env(name).filter(|v| !v.is_empty());
    if let Some(backend) = set("GDK_BACKEND") {
        // A list is tried in order: the first one GTK can open wins, as a rule the first.
        let first = backend
            .split(',')
            .next()
            .unwrap_or_default()
            .trim()
            .to_string();
        if first != "*" {
            return first.eq_ignore_ascii_case("x11");
        }
    }
    set("WAYLAND_DISPLAY").is_none() && set("DISPLAY").is_some()
}

/// Whether the X server offers DRI3, which is how WebKit gets GPU buffers for
/// a window; None when it cannot be asked.
fn has_dri3() -> Option<bool> {
    let (connection, _) = RustConnection::connect(None).ok()?;
    Some(
        connection
            .query_extension(b"DRI3")
            .ok()?
            .reply()
            .ok()?
            .present,
    )
}

/// Whether GTK should go through XWayland: on a Wayland session whose compositor
/// cannot keep a panel above the others (GNOME's Mutter has no layer-shell), the
/// island works as it does on X11, unless the person chose a backend.
fn through_xwayland(env: impl Fn(&str) -> Option<String>) -> bool {
    let set = |name: &str| env(name).is_some_and(|v| !v.is_empty());
    if set("GDK_BACKEND") || !set("WAYLAND_DISPLAY") || !set("DISPLAY") {
        return false;
    }
    env("XDG_CURRENT_DESKTOP")
        .unwrap_or_default()
        .split(':')
        .any(|desktop| desktop.eq_ignore_ascii_case("GNOME"))
}

/// Called first thing in `run`: the WebKit settings this machine needs.
pub fn before_start() {
    if through_xwayland(|name| std::env::var(name).ok()) {
        // SAFETY: nothing else is running yet, the first thing `run` does.
        unsafe { crate::programs::set_for_itself("GDK_BACKEND", "x11") };
    }
    let chosen = |name: &str| std::env::var_os(name).is_some();
    let x11 = on_x11(|name| std::env::var(name).ok());
    let appimage = std::env::var_os("APPIMAGE").is_some();
    let nvidia = std::path::Path::new("/proc/driver/nvidia/version").exists();
    for (name, value) in
        webkit_settings(chosen, x11, appimage, webkit_version(), nvidia, has_dri3())
    {
        // SAFETY: nothing else is running yet, the first thing `run` does.
        unsafe { crate::programs::set_for_itself(name, value) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SHM: (&str, &str) = ("WEBKIT_DMABUF_RENDERER_FORCE_SHM", "1");
    const NO_DMABUF: (&str, &str) = ("WEBKIT_DISABLE_DMABUF_RENDERER", "1");
    const SOFTWARE: (&str, &str) = ("WEBKIT_DISABLE_COMPOSITING_MODE", "1");
    /// The AppImage's WebKitGTK, whose DMABUF renderer leaves the island blank on X11.
    /// Calls without an `appimage` argument of their own run from the AppImage.
    const OLD: (u32, u32) = (2, 50);
    const BUFFERS: [&str; 3] = [
        "WEBKIT_DISABLE_DMABUF_RENDERER",
        "WEBKIT_DMABUF_RENDERER_FORCE_SHM",
        "WEBKIT_DMABUF_RENDERER_DISABLE_GBM",
    ];

    fn with(set: &'static [&'static str]) -> impl Fn(&str) -> bool {
        move |name| set.contains(&name)
    }

    #[test]
    fn x11_draws_without_the_dmabuf_renderer_unless_the_person_chose_otherwise() {
        assert_eq!(
            webkit_settings(with(&[]), true, true, OLD, false, Some(true)),
            [NO_DMABUF]
        );
        assert_eq!(
            webkit_settings(with(&[]), true, true, OLD, false, None),
            [NO_DMABUF]
        );
        // NVIDIA keeps shared memory: without the DMABUF renderer it draws no island body.
        assert_eq!(
            webkit_settings(with(&[]), true, true, OLD, true, Some(true)),
            [SHM]
        );
        for name in BUFFERS {
            let chosen = move |asked: &str| asked == name;
            assert_eq!(
                webkit_settings(chosen, true, true, OLD, false, Some(true)),
                []
            );
            assert_eq!(
                webkit_settings(chosen, true, true, OLD, true, Some(true)),
                []
            );
        }
    }

    #[test]
    fn the_older_way_of_drawing_never_clears_a_pixel() {
        let with = |set: &'static [(&'static str, &'static str)]| {
            move |name: &str| {
                set.iter()
                    .find(|(key, _)| *key == name)
                    .map(|(_, value)| value.to_string())
            }
        };
        assert!(draws_over_old(with(&[NO_DMABUF]), OLD));
        assert!(draws_over_old(with(&[SOFTWARE]), OLD));
        assert!(!draws_over_old(with(&[]), OLD));
        assert!(!draws_over_old(with(&[SHM]), OLD));
        assert!(!draws_over_old(
            with(&[("WEBKIT_DISABLE_DMABUF_RENDERER", "0")]),
            OLD
        ));
        // From 2.54 on neither variable brings that way back.
        assert!(!draws_over_old(with(&[NO_DMABUF, SOFTWARE]), (2, 54)));
    }

    #[test]
    fn a_webkit_of_the_distribution_keeps_its_dmabuf_renderer_on_x11() {
        // Only the AppImage's WebKit was seen blank; a .deb or .rpm uses the system's.
        for webkit in [OLD, (2, 54)] {
            assert_eq!(
                webkit_settings(with(&[]), true, false, webkit, false, Some(true)),
                []
            );
            assert_eq!(
                webkit_settings(with(&[]), true, false, webkit, true, Some(true)),
                [SHM]
            );
        }
    }

    #[test]
    fn a_newer_webkit_keeps_its_dmabuf_renderer_on_x11() {
        for webkit in [(2, 54), (2, 56), (3, 0)] {
            assert_eq!(
                webkit_settings(with(&[]), true, true, webkit, false, Some(true)),
                []
            );
            assert_eq!(
                webkit_settings(with(&[]), true, true, webkit, true, Some(true)),
                [SHM]
            );
        }
        assert_eq!(
            webkit_settings(with(&[]), true, true, (2, 52), false, Some(true)),
            [NO_DMABUF]
        );
        assert_eq!(
            webkit_settings(with(&[]), true, true, (1, 99), false, Some(true)),
            [NO_DMABUF]
        );
    }

    #[test]
    fn nvidia_draws_into_shared_memory_unless_the_person_chose_otherwise() {
        assert_eq!(
            webkit_settings(with(&[]), false, true, OLD, true, Some(true)),
            [SHM]
        );
        assert_eq!(
            webkit_settings(with(&[]), false, true, OLD, true, None),
            [SHM]
        );
        assert_eq!(
            webkit_settings(with(&[]), false, true, OLD, false, Some(true)),
            []
        );
        assert_eq!(
            webkit_settings(with(&[]), false, true, OLD, false, None),
            []
        );
        for name in BUFFERS {
            let chosen = move |asked: &str| asked == name;
            assert_eq!(
                webkit_settings(chosen, false, true, OLD, true, Some(true)),
                []
            );
        }
    }

    #[test]
    fn a_server_without_dri3_composes_in_software_unless_the_person_chose_otherwise() {
        assert_eq!(
            webkit_settings(with(&[]), true, true, OLD, false, Some(false)),
            [NO_DMABUF, SOFTWARE]
        );
        assert_eq!(
            webkit_settings(with(&[]), true, true, OLD, false, Some(true)),
            [NO_DMABUF]
        );
        assert_eq!(
            webkit_settings(with(&[]), false, true, OLD, false, Some(false)),
            [SOFTWARE]
        );
        let chosen = with(&["WEBKIT_DISABLE_COMPOSITING_MODE"]);
        assert_eq!(
            webkit_settings(chosen, true, true, OLD, false, Some(false)),
            [NO_DMABUF]
        );
        let both = with(&[
            "WEBKIT_DISABLE_COMPOSITING_MODE",
            "WEBKIT_DMABUF_RENDERER_FORCE_SHM",
        ]);
        assert_eq!(
            webkit_settings(both, true, true, OLD, false, Some(false)),
            []
        );
    }

    #[test]
    fn only_an_older_webkit_composes_in_software_without_dri3() {
        for (webkit, expected) in [
            ((2, 50), vec![SOFTWARE]),
            // Ubuntu 24.04's: blank with compositing on, drawn with it off.
            ((2, 52), vec![SOFTWARE]),
            // The other way round (#539).
            ((2, 54), vec![]),
            ((2, 56), vec![]),
            ((3, 0), vec![]),
        ] {
            for x11 in [true, false] {
                assert_eq!(
                    webkit_settings(with(&[]), x11, false, webkit, false, Some(false)),
                    expected,
                    "{webkit:?} on X11: {x11}"
                );
            }
        }
        // An AppImage that brings a newer one, and NVIDIA, which still needs shared memory.
        assert_eq!(
            webkit_settings(with(&[]), true, true, (2, 54), false, Some(false)),
            []
        );
        assert_eq!(
            webkit_settings(with(&[]), true, false, (2, 54), true, Some(false)),
            [SHM]
        );
    }

    #[test]
    fn both_settings_can_apply_to_one_machine() {
        assert_eq!(
            webkit_settings(with(&[]), true, true, OLD, true, Some(false)),
            [SHM, SOFTWARE]
        );
    }

    #[test]
    fn gtk_draws_through_x11_where_the_backend_or_the_session_says_so() {
        assert!(on_x11(env(&[("DISPLAY", ":0")])), "an X11 session");
        assert!(on_x11(env(&[("DISPLAY", ":0"), ("WAYLAND_DISPLAY", "")])));
        assert!(
            on_x11(env(&[
                ("WAYLAND_DISPLAY", "wayland-0"),
                ("DISPLAY", ":0"),
                ("GDK_BACKEND", "x11"),
            ])),
            "GNOME through XWayland"
        );
        assert!(on_x11(env(&[
            ("WAYLAND_DISPLAY", "wayland-0"),
            ("GDK_BACKEND", "x11,wayland")
        ])));
        assert!(on_x11(env(&[("DISPLAY", ":0"), ("GDK_BACKEND", "X11")])));
        assert!(
            !on_x11(env(&[("WAYLAND_DISPLAY", "wayland-0"), ("DISPLAY", ":0")])),
            "KDE on Wayland"
        );
        assert!(
            !on_x11(env(&[("DISPLAY", ":0"), ("GDK_BACKEND", "wayland,x11")])),
            "the person chose"
        );
        assert!(!on_x11(env(&[("WAYLAND_DISPLAY", "wayland-0")])));
        assert!(!on_x11(env(&[])), "no display at all");
        assert!(
            on_x11(env(&[("DISPLAY", ":0"), ("GDK_BACKEND", "*")])),
            "any backend: the session decides"
        );
        assert!(!on_x11(env(&[
            ("WAYLAND_DISPLAY", "wayland-0"),
            ("DISPLAY", ":0"),
            ("GDK_BACKEND", "*")
        ])));
    }

    fn env(pairs: &'static [(&'static str, &'static str)]) -> impl Fn(&str) -> Option<String> {
        move |name| {
            pairs
                .iter()
                .find(|(n, _)| *n == name)
                .map(|(_, v)| (*v).to_string())
        }
    }

    #[test]
    fn gnome_on_wayland_goes_through_xwayland_and_other_desktops_do_not() {
        assert!(through_xwayland(env(&[
            ("WAYLAND_DISPLAY", "wayland-0"),
            ("DISPLAY", ":0"),
            ("XDG_CURRENT_DESKTOP", "ubuntu:GNOME"),
        ])));
        assert!(through_xwayland(env(&[
            ("WAYLAND_DISPLAY", "wayland-0"),
            ("DISPLAY", ":1"),
            ("XDG_CURRENT_DESKTOP", "GNOME"),
        ])));
        assert!(
            !through_xwayland(env(&[
                ("WAYLAND_DISPLAY", "wayland-0"),
                ("DISPLAY", ":0"),
                ("XDG_CURRENT_DESKTOP", "KDE"),
            ])),
            "KWin has layer-shell"
        );
        assert!(
            !through_xwayland(env(&[
                ("WAYLAND_DISPLAY", "wayland-0"),
                ("DISPLAY", ":0"),
                ("XDG_CURRENT_DESKTOP", "GNOME"),
                ("GDK_BACKEND", "wayland"),
            ])),
            "the person chose"
        );
        assert!(
            !through_xwayland(env(&[
                ("WAYLAND_DISPLAY", "wayland-0"),
                ("XDG_CURRENT_DESKTOP", "GNOME"),
            ])),
            "no XWayland to go through"
        );
        assert!(
            !through_xwayland(env(&[("DISPLAY", ":0"), ("XDG_CURRENT_DESKTOP", "GNOME"),])),
            "an X11 session"
        );
    }

    /// By hand on a nested X server (Xephyr has no DRI3): DISPLAY=:97 cargo test live_dri3 -- --ignored
    #[test]
    #[ignore = "asks the X server of DISPLAY, which is only for a nested one"]
    fn live_dri3() {
        assert_eq!(has_dri3(), Some(false));
    }
}
