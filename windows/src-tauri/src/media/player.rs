// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! SMTC sources include desktop image names as well as packaged app IDs.
//! Opening every source through Explorer can silently open Documents instead.

fn valid_source(source: &str) -> bool {
    !source.trim().is_empty()
        && !source.chars().any(char::is_control)
        && !source.contains(['"', '&', '|', '<', '>', '/', '\\', ':'])
}

fn desktop_image(source: &str) -> Option<String> {
    if !valid_source(source) || source.contains('!') {
        return None;
    }
    Some(if source.to_ascii_lowercase().ends_with(".exe") {
        source.to_string()
    } else {
        format!("{source}.exe")
    })
}

/// A window that may be the player's.
#[derive(Clone, Debug, Default)]
struct Candidate {
    handle: isize,
    /// The app ID the window goes by in the taskbar; empty when it has none.
    app: String,
    title: String,
    /// The player's program made it.
    program: bool,
    /// Kept above all others, as a browser's picture-in-picture is.
    floating: bool,
}

/// Whether a window going by `app` is the player's. A browser names the
/// windows of a profile after itself: `Chrome.UserData.Profile1`.
fn belongs(app: &str, source: &str) -> bool {
    !source.is_empty()
        && app
            .split_at_checked(source.len())
            .is_some_and(|(name, rest)| {
                name.eq_ignore_ascii_case(source)
                    && (rest.is_empty() || rest.starts_with(['.', ';']))
            })
}

/// The window to bring forward, of `windows` from the topmost down. Those
/// that go by the player's own ID come before others of its program (a web
/// app before the browser that runs it), then the one showing the song. One
/// that floats is in sight already, so it comes last.
fn pick(windows: &[Candidate], source: &str, track: &str) -> Option<isize> {
    let mut own: Vec<_> = windows.iter().filter(|w| belongs(&w.app, source)).collect();
    if own.is_empty() {
        own = windows.iter().filter(|w| w.program).collect();
    }
    own.sort_by_key(|w| w.floating);
    own.iter()
        .find(|w| super::names_track(&w.title, track))
        .or_else(|| own.iter().find(|w| w.app.eq_ignore_ascii_case(source)))
        // A profile's window before a web app's, which plays under its own ID.
        .or_else(|| own.iter().find(|w| w.app.contains(".UserData.")))
        .or_else(|| own.first())
        .map(|w| w.handle)
}

/// The windows a taskbar would show, from the topmost down.
#[cfg(windows)]
fn windows(program: &[u32]) -> Vec<Candidate> {
    use windows::Win32::Foundation::{HWND, LPARAM};
    use windows::Win32::UI::WindowsAndMessaging::{
        EnumWindows, GW_OWNER, GWL_EXSTYLE, GetWindow, GetWindowLongW, GetWindowTextW,
        GetWindowThreadProcessId, IsWindowVisible, WS_EX_TOOLWINDOW, WS_EX_TOPMOST,
    };
    use windows::core::BOOL;

    unsafe extern "system" fn visit(hwnd: HWND, found: LPARAM) -> BOOL {
        let found = unsafe { &mut *(found.0 as *mut Vec<HWND>) };
        found.push(hwnd);
        BOOL(1)
    }
    let mut all: Vec<HWND> = Vec::new();
    unsafe {
        let _ = EnumWindows(Some(visit), LPARAM(&mut all as *mut _ as isize));
        all.into_iter()
            .filter(|&hwnd| {
                IsWindowVisible(hwnd).as_bool()
                    && GetWindow(hwnd, GW_OWNER).map_or(true, |owner| owner.0.is_null())
                    && GetWindowLongW(hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOOLWINDOW.0 == 0
            })
            .filter_map(|hwnd| {
                let mut text = [0u16; 1024];
                let length = GetWindowTextW(hwnd, &mut text) as usize;
                if length == 0 {
                    return None;
                }
                let mut pid = 0;
                GetWindowThreadProcessId(hwnd, Some(&mut pid));
                Some(Candidate {
                    handle: hwnd.0 as isize,
                    app: app_id(hwnd).unwrap_or_default(),
                    title: String::from_utf16_lossy(&text[..length]),
                    program: program.contains(&pid),
                    floating: GetWindowLongW(hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOPMOST.0 != 0,
                })
            })
            .collect()
    }
}

/// The app ID a window carries (`System.AppUserModel.ID`).
#[cfg(windows)]
fn app_id(hwnd: windows::Win32::Foundation::HWND) -> Option<String> {
    use windows::Win32::Foundation::PROPERTYKEY;
    use windows::Win32::UI::Shell::PropertiesSystem::{
        IPropertyStore, SHGetPropertyStoreForWindow,
    };
    const APP_ID: PROPERTYKEY = PROPERTYKEY {
        fmtid: windows::core::GUID::from_u128(0x9f4c2855_9f79_4b39_a8d0_e1d42de1d5f3),
        pid: 5,
    };
    unsafe {
        let store: IPropertyStore = SHGetPropertyStoreForWindow(hwnd).ok()?;
        let value = store.GetValue(&APP_ID).ok()?.to_string();
        (!value.is_empty()).then_some(value)
    }
}

/// The program the Start menu opens for an app ID. Opera's windows carry no
/// ID, so only its shortcut tells what `OperaSoftware.OperaWebBrowser.…` is.
#[cfg(windows)]
fn installed_program(source: &str) -> Option<std::path::PathBuf> {
    use windows::Win32::Foundation::PROPERTYKEY;
    use windows::Win32::System::Com::CoTaskMemFree;
    use windows::Win32::UI::Shell::{IShellItem2, SHCreateItemFromParsingName};
    use windows::core::HSTRING;
    // System.Link.TargetParsingPath
    const TARGET: PROPERTYKEY = PROPERTYKEY {
        fmtid: windows::core::GUID::from_u128(0xb9b4b3fc_2b51_4a42_b5d8_324146afcf25),
        pid: 2,
    };
    unsafe {
        let name = HSTRING::from(format!("shell:AppsFolder\\{source}"));
        let item: IShellItem2 = SHCreateItemFromParsingName(&name, None).ok()?;
        let value = item.GetString(&TARGET).ok()?;
        let path = value.to_string().unwrap_or_default();
        CoTaskMemFree(Some(value.0.cast()));
        let path = std::path::PathBuf::from(path);
        (path.is_absolute()
            && path
                .extension()
                .is_some_and(|e| e.eq_ignore_ascii_case("exe")))
        .then_some(path)
    }
}

/// Brings the player forward: the window that shows `track` when it has
/// several, or the program itself when it has none.
#[cfg(windows)]
pub fn open_player(source: &str, track: &str) -> bool {
    use crate::hosts::{console, process};
    use windows::Win32::System::Com::{CLSCTX_LOCAL_SERVER, CoCreateInstance};
    use windows::Win32::UI::Shell::{
        AO_NOERRORUI, ApplicationActivationManager, IApplicationActivationManager,
    };
    use windows::core::PCWSTR;

    let Ok(_apartment) = crate::com::Apartment::sta() else {
        return false;
    };
    let mut image = desktop_image(source);
    let mut pids = image
        .as_deref()
        .map(process::pids_named)
        .unwrap_or_default();
    let show = |pids: &[u32]| pick(&windows(pids), source, track).is_some_and(console::raise);
    // Windows itself brings a Store app forward, below. A closed one can leave
    // a window behind that counts as visible and shows nothing.
    if !source.contains('!') && show(&pids) {
        return true;
    }
    if !valid_source(source) {
        return false;
    }
    // The ID says nothing about the program: ask the Start menu.
    if pids.is_empty()
        && let Some(program) = installed_program(source)
        && let (Some(name), Some(folder)) = (program.file_name(), program.parent())
    {
        let name = name.to_string_lossy().into_owned();
        pids = process::pids_named(&name);
        pids.retain(|&pid| {
            crate::shell::process_path(pid).is_some_and(|path| {
                let folder = folder.to_string_lossy().to_lowercase();
                std::path::Path::new(&path.to_lowercase()).starts_with(folder)
            })
        });
        image = Some(name);
        if !pids.is_empty() && show(&pids) {
            return true;
        }
    }
    if let Some(image) = image {
        // Restore a minimized player or focus its existing main window.
        if pids.iter().any(|&pid| console::raise_process_window(pid)) {
            return true;
        }
        // A tray-only player may have no visible window. Ask its existing
        // executable to show itself; never execute a path supplied by the UI.
        for pid in pids {
            if let Some(path) = crate::shell::process_path(pid)
                && std::path::Path::new(&path)
                    .file_name()
                    .is_some_and(|name| name.to_string_lossy().eq_ignore_ascii_case(&image))
                && std::process::Command::new(path).spawn().is_ok()
            {
                return true;
            }
        }
    }
    // Store apps such as Apple Music / packaged Spotify have an AUMID, not
    // an executable name. Activation reports failure instead of opening a folder.
    let id: Vec<u16> = source.encode_utf16().chain(Some(0)).collect();
    unsafe {
        let Ok(activation): Result<IApplicationActivationManager, _> =
            CoCreateInstance(&ApplicationActivationManager, None, CLSCTX_LOCAL_SERVER)
        else {
            return false;
        };
        activation
            .ActivateApplication(PCWSTR(id.as_ptr()), PCWSTR::null(), AO_NOERRORUI)
            .is_ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn window(handle: isize, app: &str, title: &str) -> Candidate {
        Candidate {
            handle,
            app: app.into(),
            title: title.into(),
            ..Candidate::default()
        }
    }

    // IDs as Windows reported them (#694).
    #[test]
    fn a_browser_is_found_by_the_id_its_windows_carry() {
        for source in [
            "Brave.QPA6A533Q7HZV74DGXBPB25UVQ",
            "Vivaldi.QPA6A533Q7HZV74DGXBPB25UVQ",
            "308046B0AF4A39CB",
            "Chrome.127.0.0.1_/page.html",
        ] {
            let windows = [
                window(1, "", "Program Manager"),
                window(2, "MSEdge", "News"),
                window(3, source, "Song - YouTube"),
            ];
            assert_eq!(pick(&windows, source, "Song"), Some(3), "{source}");
            assert_eq!(pick(&windows[..2], source, "Song"), None, "{source}");
        }
    }

    #[test]
    fn the_window_showing_the_song_wins_over_the_topmost() {
        let windows = [
            window(1, "Chrome", "Mail - Google Chrome"),
            window(2, "Chrome.UserData.Profile1", "(2)  Song Name - YouTube"),
            window(3, "ChromeBeta", "song name"),
        ];
        assert_eq!(pick(&windows, "Chrome", "song name"), Some(2));
        // The song's tab is behind another: the browser still comes forward.
        assert_eq!(pick(&windows, "Chrome", "Else"), Some(1));
        assert_eq!(pick(&windows[1..], "Chrome", ""), Some(2));
    }

    #[test]
    fn a_profiles_window_wins_over_a_web_apps() {
        let windows = [
            window(1, "Chrome._crx_abc", "Gmail"),
            window(2, "Chrome.UserData.Profile1", "News - Google Chrome"),
        ];
        assert_eq!(pick(&windows, "Chrome", "Song"), Some(2));
        let private = [window(3, "308046B0AF4A39CB;PrivateBrowsingAUMID", "News")];
        assert_eq!(pick(&private, "308046B0AF4A39CB", "Song"), Some(3));
    }

    #[test]
    fn a_picture_in_picture_does_not_stand_in_for_the_browser() {
        let windows = [
            Candidate {
                floating: true,
                ..window(1, "Chrome", "Picture in picture")
            },
            window(2, "Chrome", "Mail - Google Chrome"),
        ];
        assert_eq!(pick(&windows, "Chrome", "Song"), Some(2));
        assert_eq!(pick(&windows[..1], "Chrome", "Song"), Some(1));
    }

    #[test]
    fn a_web_app_wins_over_its_browser_and_a_program_without_an_id_is_found() {
        let program = |w: Candidate| Candidate { program: true, ..w };
        let windows = [
            program(window(1, "Chrome", "Song - Chrome")),
            program(window(2, "Chrome._crx_abc", "Music")),
        ];
        assert_eq!(pick(&windows, "Chrome._crx_abc", "Song"), Some(2));
        let opera = "OperaSoftware.OperaWebBrowser.1798752468";
        let windows = [
            window(1, "", "Song"),
            program(window(2, "", "Mail - Opera")),
        ];
        assert_eq!(pick(&windows, opera, "Song"), Some(2));
        assert_eq!(pick(&windows, "", "Song"), Some(2));
    }

    #[test]
    fn desktop_sources_resolve_to_exact_process_names() {
        assert_eq!(desktop_image("Spotify.exe").as_deref(), Some("Spotify.exe"));
        assert_eq!(desktop_image("SPOTIFY.EXE").as_deref(), Some("SPOTIFY.EXE"));
        assert_eq!(desktop_image("MSEdge").as_deref(), Some("MSEdge.exe"));
        assert_eq!(desktop_image("Brave").as_deref(), Some("Brave.exe"));
        assert_eq!(desktop_image("vlc.exe").as_deref(), Some("vlc.exe"));
    }

    #[test]
    fn store_ids_use_activation_instead_of_process_name_guessing() {
        for source in [
            "SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify",
            "AppleInc.AppleMusicWin_nzyj5cx40ttqa!App",
        ] {
            assert!(valid_source(source));
            assert!(desktop_image(source).is_none());
        }
    }

    #[test]
    fn paths_arguments_and_control_characters_are_rejected() {
        for source in [
            "",
            "  ",
            "C:\\Spotify.exe",
            "../Spotify.exe",
            "spotify:album:x",
            "Spotify.exe\0",
            "Spotify.exe\n",
            "\"Spotify.exe\"",
            "Spotify.exe & calc.exe",
        ] {
            assert!(!valid_source(source));
            assert!(desktop_image(source).is_none());
        }
    }

    #[cfg(windows)]
    #[test]
    #[ignore = "requires a running Spotify desktop player and an interactive desktop"]
    fn focuses_running_spotify() {
        use windows::Win32::UI::WindowsAndMessaging::{
            GetForegroundWindow, GetWindowThreadProcessId,
        };
        assert!(!open_player("Openbar.MissingPlayer_0000000000000!App", ""));
        assert!(!crate::hosts::process::pids_named("Spotify.exe").is_empty());
        assert!(open_player("Spotify.exe", ""));
        for _ in 0..40 {
            let mut pid = 0;
            unsafe {
                GetWindowThreadProcessId(GetForegroundWindow(), Some(&mut pid));
            }
            if crate::shell::process_path(pid)
                .is_some_and(|p| p.to_ascii_lowercase().ends_with("\\spotify.exe"))
            {
                return;
            }
            std::thread::sleep(std::time::Duration::from_millis(50));
        }
        panic!("Spotify did not become the foreground application");
    }
}
