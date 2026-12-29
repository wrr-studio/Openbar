// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Programs that aren't Openbar's: the agents, git, a terminal, the browser.
//!
//! The AppImage's launcher puts the package's folder into the environment,
//! where GTK, glib and more have other versions than the computer's. Openbar
//! runs on those, and what it starts must not: with them Node, Python,
//! `curl`, ffmpeg or a terminal made with GTK 4 may not start at all, and git
//! reaches no server over https. An editor would hand them on to everything
//! that runs in it.

use std::ffi::OsStr;
#[cfg(target_os = "linux")]
use std::path::{Path, PathBuf};
use std::process::Command;
#[cfg(target_os = "linux")]
use std::sync::Mutex;

/// A command that runs with the computer's own libraries.
pub fn command(program: impl AsRef<OsStr>) -> Command {
    #[cfg_attr(not(target_os = "linux"), allow(unused_mut))]
    let mut command = Command::new(program);
    #[cfg(target_os = "linux")]
    for (name, value) in changes() {
        match value {
            Some(value) => command.env(name, value),
            None => command.env_remove(name),
        };
    }
    #[cfg(target_os = "linux")]
    if let Some(folder) = folder() {
        command.current_dir(folder);
    }
    command
}

/// Where a program starts that is given no folder, if not in Openbar's own:
/// the AppImage's launcher goes into the package, and whatever stays in there
/// keeps it mounted when Openbar has long ended.
#[cfg(target_os = "linux")]
pub fn folder() -> Option<PathBuf> {
    let package = package(&own())?;
    let inside = std::env::current_dir().is_ok_and(|at| at.starts_with(package));
    crate::hooks::installer::home_dir().filter(|home| inside && home.is_dir())
}

/// The same for an app the desktop starts.
#[cfg(target_os = "linux")]
pub fn launch_context() -> gtk::gio::AppLaunchContext {
    use gtk::gio::prelude::AppLaunchContextExt;
    let context = gtk::gio::AppLaunchContext::new();
    for (name, value) in changes() {
        match value {
            Some(value) => context.setenv(name, value),
            None => context.unsetenv(name),
        }
    }
    context
}

// MARK: Links

/// Opens a link with what the desktop has for it: the browser, or the app
/// whose link it is.
pub fn open_link(address: &str) -> bool {
    #[cfg(target_os = "linux")]
    return on_its_own(command("xdg-open").arg(address)) || {
        let context = launch_context();
        gtk::gio::AppInfo::launch_default_for_uri(address, Some(&context)).is_ok()
    };
    #[cfg(not(target_os = "linux"))]
    tauri_plugin_opener::open_url(address, None::<&str>).is_ok()
}

/// Starts a program that is nobody's child and of no terminal, so that it
/// outlives Openbar and leaves nothing to clear up. False when there is none.
#[cfg(target_os = "linux")]
fn on_its_own(command: &mut Command) -> bool {
    use std::io::Error;
    use std::os::unix::process::CommandExt;
    use std::process::Stdio;
    let command = command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    // SAFETY: only async-signal-safe calls between fork and exec.
    unsafe {
        command.pre_exec(|| match libc::fork() {
            -1 => Err(Error::last_os_error()),
            0 if libc::setsid() < 0 => Err(Error::last_os_error()),
            0 => Ok(()),
            _ => libc::_exit(0),
        });
    }
    command.status().is_ok()
}

/// The pages' `openUrl`. On Linux in place of the opener plugin's own, which
/// gives the browser everything Openbar runs with.
pub fn links<R: tauri::Runtime>() -> impl tauri::plugin::Plugin<R> + 'static {
    #[cfg(target_os = "linux")]
    return tauri::plugin::Builder::<R, ()>::new("opener")
        .invoke_handler(tauri::generate_handler![open_url])
        .build();
    #[cfg(not(target_os = "linux"))]
    tauri_plugin_opener::init()
}

#[cfg(target_os = "linux")]
#[tauri::command(async)]
fn open_url(url: String) -> Result<(), String> {
    if !may_be_opened(&url) {
        return Err(format!("Not allowed to open url {url}"));
    }
    open_link(&url)
        .then_some(())
        .ok_or("nothing opens it".into())
}

/// The links the plugin opens for a page: an agent's words may hold any.
#[cfg(target_os = "linux")]
fn may_be_opened(url: &str) -> bool {
    let kinds = ["http://", "https://", "mailto:", "tel:"];
    let start = |kind: &&str| {
        let given = url.get(..kind.len());
        given.is_some_and(|given| given.eq_ignore_ascii_case(kind))
    };
    kinds.iter().any(start)
}

// MARK: The environment

/// Environment variables, by name.
#[cfg(target_os = "linux")]
pub type Variables = Vec<(String, String)>;

/// The names of what Openbar set for its own windows.
#[cfg(target_os = "linux")]
static FOR_ITSELF: Mutex<Vec<&str>> = Mutex::new(Vec::new());

/// Sets a variable nobody had set, for Openbar's own windows and no program
/// it starts.
///
/// # Safety
///
/// Nothing else may be running yet, as for `std::env::set_var`.
#[cfg(target_os = "linux")]
pub unsafe fn set_for_itself(name: &'static str, value: &str) {
    // SAFETY: the caller's.
    unsafe { std::env::set_var(name, value) };
    FOR_ITSELF.lock().unwrap().push(name);
}

/// The app's environment, but for a variable that is no text.
#[cfg(target_os = "linux")]
fn own() -> Variables {
    std::env::vars_os()
        .filter_map(|(name, value)| Some((name.into_string().ok()?, value.into_string().ok()?)))
        .collect()
}

/// The app's environment, as another program gets it.
#[cfg(target_os = "linux")]
pub fn environment() -> Variables {
    given(own(), &FOR_ITSELF.lock().unwrap())
}

/// What another program gets of `list`.
#[cfg(target_os = "linux")]
fn given(list: Variables, for_itself: &[&str]) -> Variables {
    let mut list = outside_package(list);
    list.retain(|(name, _)| !for_itself.contains(&name.as_str()));
    list
}

/// What another program gets otherwise than the app has it; None: not at all.
#[cfg(target_os = "linux")]
fn changes() -> Vec<(String, Option<String>)> {
    changes_in(own(), &FOR_ITSELF.lock().unwrap())
}

#[cfg(target_os = "linux")]
fn changes_in(list: Variables, for_itself: &[&str]) -> Vec<(String, Option<String>)> {
    let theirs: std::collections::HashMap<String, String> =
        given(list.clone(), for_itself).into_iter().collect();
    list.into_iter()
        .filter_map(|(name, value)| {
            let given = theirs.get(&name);
            (given != Some(&value)).then(|| (name, given.cloned()))
        })
        .collect()
}

/// The AppImage's folder. Installed otherwise Openbar has none, whatever a
/// variable of that name says.
#[cfg(target_os = "linux")]
fn package(list: &Variables) -> Option<PathBuf> {
    let (_, folder) = list.iter().find(|(name, _)| name == "APPDIR")?;
    let folder = Path::new(folder);
    (folder.is_absolute() && folder.join("AppRun").exists()).then(|| folder.to_owned())
}

/// `list` without what the AppImage's launcher put there.
#[cfg(target_os = "linux")]
fn outside_package(list: Variables) -> Variables {
    let Some(package) = package(&list) else {
        return list;
    };
    let inside = |part: &str| Path::new(part).starts_with(&package);
    // Set whatever they were before, and without the package's folder in them.
    let launchers = |name: &str| {
        matches!(
            name,
            "APPDIR" | "APPIMAGE" | "ARGV0" | "OWD" | "GTK_THEME" | "PYTHONDONTWRITEBYTECODE"
        )
    };
    list.into_iter()
        .filter(|(name, _)| !launchers(name))
        .filter_map(|(name, value)| {
            if !value.split(':').any(inside) {
                return Some((name, value));
            }
            let mut kept: Vec<&str> = value
                .split(':')
                .filter(|part| !part.is_empty() && !inside(part))
                .collect();
            // The launcher puts this one in as well, in front of the others.
            if name == "XDG_DATA_DIRS" && kept.first() == Some(&"/usr/share") {
                kept.remove(0);
            }
            (!kept.is_empty()).then(|| (name, kept.join(":")))
        })
        .collect()
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;

    fn set(list: &[(&str, &str)]) -> Variables {
        let pairs = list.iter();
        pairs.map(|(n, v)| ((*n).into(), (*v).into())).collect()
    }

    /// A folder like the one an AppImage is mounted at.
    fn mounted(name: &str) -> String {
        let folder = std::env::temp_dir().join(format!("openbar-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        std::fs::write(folder.join("AppRun"), "").unwrap();
        folder.to_str().unwrap().to_owned()
    }

    #[test]
    fn a_program_gets_nothing_of_the_appimages_own() {
        let plain = set(&[
            ("PATH", "/usr/bin"),
            ("HOME", "/home/me"),
            ("GTK_THEME", "Mine"),
            ("MANPATH", "/x:"),
        ]);
        assert_eq!(outside_package(plain.clone()), plain);
        assert_eq!(changes_in(plain.clone(), &[]), []);
        // Nor what it set for its own windows.
        assert_eq!(
            changes_in(plain, &["GTK_THEME", "GDK_BACKEND"]),
            [("GTK_THEME".into(), None)]
        );
        let at = mounted("package");
        let (gtk, python) = (format!("{at}//usr/lib/gtk-3.0"), format!("{at}/usr/"));
        // Nothing was there before, which leaves a colon at the end.
        let libraries = format!("{at}/usr/lib/:{at}/lib/:");
        let path = format!("{at}/usr/bin:/usr/bin:{at}-mine/bin");
        let packed = set(&[
            ("APPDIR", &at),
            ("APPIMAGE", "/home/me/Openbar.AppImage"),
            ("GTK_THEME", "Adwaita:light"),
            ("GTK_PATH", &gtk),
            ("PYTHONHOME", &python),
            ("PYTHONDONTWRITEBYTECODE", "1"),
            ("LD_LIBRARY_PATH", &libraries),
            ("PATH", &path),
            ("HOME", "/home/me"),
            ("MANPATH", "/x:"),
        ]);
        // A neighbour whose name only begins the same is none of the package's.
        let left = format!("/usr/bin:{at}-mine/bin");
        assert_eq!(
            outside_package(packed.clone()),
            set(&[("PATH", &left), ("HOME", "/home/me"), ("MANPATH", "/x:")])
        );
        // The launcher's own `/usr/share` goes with the package's; the person's stays.
        let folders = |list: &str| {
            let list = format!("{at}/usr/share:/usr/share:{at}/usr/share/:{list}");
            let given = set(&[("APPDIR", &at), ("XDG_DATA_DIRS", &list)]);
            outside_package(given).pop().map(|(_, value)| value)
        };
        assert_eq!(folders(""), None);
        let mine = "/usr/local/share:/usr/share";
        assert_eq!(folders(mine).as_deref(), Some(mine));

        let changed = changes_in(packed, &[]);
        assert!(changed.contains(&("PATH".into(), Some(left))));
        assert!(changed.contains(&("LD_LIBRARY_PATH".into(), None)));
        assert!(
            !changed
                .iter()
                .any(|(name, _)| name == "HOME" || name == "MANPATH")
        );
        std::fs::remove_dir_all(at).unwrap();
    }

    #[test]
    fn a_variable_that_names_no_package_changes_nothing() {
        for folder in ["", "/", "usr", "/home/me", "/tmp"] {
            let list = set(&[
                ("APPDIR", folder),
                ("HOME", "/home/me"),
                ("PATH", "/usr/bin:/home/me/bin"),
                ("GTK_THEME", "Mine"),
            ]);
            assert_eq!(outside_package(list.clone()), list, "{folder:?}");
        }
    }

    #[test]
    fn a_page_opens_links_and_nothing_else() {
        for opened in [
            "https://example.com/a?b=c",
            "HTTP://localhost:3000",
            "mailto:someone@example.com",
            "tel:123",
        ] {
            assert!(may_be_opened(opened), "{opened}");
        }
        for refused in [
            "file:///etc/passwd",
            "vscode://file/x",
            "/usr/bin/true",
            "--help",
            "https:",
            "",
        ] {
            assert!(!may_be_opened(refused), "{refused}");
        }
    }

    #[test]
    fn what_is_opened_is_nobodys_child() {
        let file = std::env::temp_dir().join(format!("openbar-opened-{}", std::process::id()));
        let line = "echo \"$PPID $1\" > \"$0.new\" && mv \"$0.new\" \"$0\"";
        assert!(on_its_own(
            Command::new("sh")
                .args(["-c", line])
                .arg(&file)
                .arg("two words")
        ));
        let mut said = String::new();
        for _ in 0..500 {
            said = std::fs::read_to_string(&file).unwrap_or_default();
            if !said.is_empty() {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        let _ = std::fs::remove_file(&file);
        let (parent, given) = said.trim().split_once(' ').expect("it never ran");
        assert_ne!(parent, std::process::id().to_string());
        assert_eq!(given, "two words");
        assert!(!on_its_own(&mut Command::new("/nowhere/to-be-found")));
    }
}
