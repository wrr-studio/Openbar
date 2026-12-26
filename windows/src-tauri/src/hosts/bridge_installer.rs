// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Installs the IDE bridge extension (windows/tools/ide-bridge) into the
//! VS Code-family editors on this PC (spec 02-sessions §6.2.2). The extension
//! travels inside the exe; each install zips it into a .vsix and hands that
//! to the editor's own CLI.

use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use serde::Serialize;
use serde_json::Value;

const EXTENSION_ID: &str = "openbar.openbar-terminal-bridge";
const PACKAGE_JSON: &[u8] = include_bytes!("../../../tools/ide-bridge/extension/package.json");
const VSIX_FILES: [(&str, &[u8]); 4] = [
    (
        "[Content_Types].xml",
        include_bytes!("../../../tools/ide-bridge/[Content_Types].xml"),
    ),
    (
        "extension.vsixmanifest",
        include_bytes!("../../../tools/ide-bridge/extension.vsixmanifest"),
    ),
    ("extension/package.json", PACKAGE_JSON),
    (
        "extension/extension.js",
        include_bytes!("../../../tools/ide-bridge/extension/extension.js"),
    ),
];
const INSTALL_TIMEOUT: Duration = Duration::from_secs(120);
const UNINSTALL_TIMEOUT: Duration = Duration::from_secs(60);

#[cfg(target_os = "linux")]
#[path = "../linux/ide.rs"]
mod linux_ide;

/// One install at a time: Settings and the update at launch may overlap.
static WORK: Mutex<()> = Mutex::new(());

struct Editor {
    id: &'static str,
    name: &'static str,
    /// The install folder, under Programs or Program Files.
    folders: &'static [&'static str],
    clis: &'static [&'static str],
    /// Tells an editor's CLI from a fork's: Cursor also ships a `code.cmd`.
    exes: &'static [&'static str],
    /// Used when product.json can't name the data folder.
    data_folder: &'static str,
}

const EDITORS: [Editor; 5] = [
    Editor {
        id: "vscode",
        name: "VS Code",
        folders: &["Microsoft VS Code"],
        clis: &["code.cmd"],
        exes: &["Code.exe"],
        data_folder: ".vscode",
    },
    Editor {
        id: "vscode-insiders",
        name: "VS Code Insiders",
        folders: &["Microsoft VS Code Insiders"],
        clis: &["code-insiders.cmd"],
        exes: &["Code - Insiders.exe"],
        data_folder: ".vscode-insiders",
    },
    Editor {
        id: "cursor",
        name: "Cursor",
        folders: &["cursor"],
        clis: &["cursor.cmd"],
        exes: &["Cursor.exe"],
        data_folder: ".cursor",
    },
    Editor {
        id: "antigravity",
        name: "Antigravity",
        folders: &["Antigravity IDE", "Antigravity"],
        clis: &["antigravity-ide.cmd", "antigravity.cmd"],
        exes: &["Antigravity IDE.exe", "Antigravity.exe"],
        data_folder: ".antigravity-ide",
    },
    Editor {
        id: "windsurf",
        name: "Windsurf",
        // Now called Devin.
        folders: &["Devin", "Windsurf"],
        clis: &["devin-desktop.cmd", "windsurf.cmd"],
        exes: &["Devin.exe", "Windsurf.exe"],
        data_folder: ".windsurf",
    },
];

/// Where to look, passed in so tests can build a PC in a temp folder.
struct Places {
    home: PathBuf,
    /// Folders holding per-user and per-machine installs.
    roots: Vec<PathBuf>,
    path: Vec<PathBuf>,
}

impl Places {
    fn of_this_pc() -> Option<Self> {
        let home = std::env::var_os("USERPROFILE")
            .or_else(|| std::env::var_os("HOME"))
            .map(PathBuf::from)?;
        let mut roots = Vec::new();
        if let Some(local) = std::env::var_os("LOCALAPPDATA") {
            roots.push(PathBuf::from(local).join("Programs"));
        }
        for variable in ["ProgramW6432", "ProgramFiles", "ProgramFiles(x86)"] {
            if let Some(folder) = std::env::var_os(variable) {
                roots.push(PathBuf::from(folder));
            }
        }
        Some(Self {
            home,
            roots,
            path: crate::agent_usage::search_path(),
        })
    }
}

struct Found<'a> {
    editor: &'a Editor,
    cli: PathBuf,
    extensions: PathBuf,
}

/// The folder above `cli` holding the editor's exe: `bin\code.cmd` in VS Code,
/// `resources\app\bin\cursor.cmd` in Cursor.
fn install_root(cli: &Path, editor: &Editor) -> Option<PathBuf> {
    cli.ancestors()
        .skip(1)
        .take(5)
        .find(|folder| editor.exes.iter().any(|exe| folder.join(exe).is_file()))
        .map(Path::to_path_buf)
}

/// product.json sits in the install folder, or since VS Code 1.144 in a folder
/// named after the build inside it.
fn product_files(root: &Path) -> Vec<PathBuf> {
    let inside = std::fs::read_dir(root)
        .into_iter()
        .flatten()
        .filter_map(Result::ok)
        .map(|entry| entry.path());
    std::iter::once(root.to_path_buf())
        .chain(inside)
        .map(|folder| folder.join("resources").join("app").join("product.json"))
        .filter(|file| file.is_file())
        .collect()
}

/// Whether the folder holds an editor built on VS Code. Google's agent app,
/// packed in an `app.asar`, isn't one, whatever an older editor left there.
pub fn is_editor_folder(root: &Path) -> bool {
    !product_files(root).is_empty() && !root.join("resources").join("app.asar").is_file()
}

/// A folder of the home folder that the editor's product.json names under `key`.
fn data_folder(root: &Path, key: &str) -> Option<String> {
    product_files(root)
        .iter()
        .filter_map(|file| std::fs::read(file).ok())
        .filter_map(|bytes| serde_json::from_slice::<Value>(&bytes).ok())
        .find_map(|product| product[key].as_str().map(str::to_owned))
        // Only ever a folder directly under the home folder.
        .filter(|name| {
            let mut parts = Path::new(name).components();
            matches!(parts.next(), Some(std::path::Component::Normal(_))) && parts.next().is_none()
        })
}

/// Whether the editor took over from an older one and hasn't been opened yet.
/// Devin copies Windsurf's settings and extensions at its first start, and
/// never does once its command line has made its folders. So it is left alone
/// until then, and gets the extension with the rest.
fn awaits_first_start(home: &Path, root: &Path) -> bool {
    let (Some(new), Some(old)) = (
        data_folder(root, "dataFolderName"),
        data_folder(root, "oldDataFolderName"),
    ) else {
        return false;
    };
    new != old && home.join(old).is_dir() && !home.join(new).join("extensions").is_dir()
}

/// `~/<dataFolderName>/extensions`, which is how the editors themselves work it out.
fn extensions_folder(home: &Path, root: &Path, editor: &Editor) -> PathBuf {
    let named = data_folder(root, "dataFolderName");
    home.join(named.as_deref().unwrap_or(editor.data_folder))
        .join("extensions")
}

/// The editor the extension goes in: the newest of its names installed here.
fn find<'a>(editor: &'a Editor, places: &Places) -> Option<Found<'a>> {
    find_all(editor, places).into_iter().next()
}

/// Every install of the editor, one for each extensions folder: Windsurf can
/// still be there beside Devin.
fn find_all<'a>(editor: &'a Editor, places: &Places) -> Vec<Found<'a>> {
    #[cfg(target_os = "linux")]
    let mut all = linux_ide::all_on_path(editor, places);
    #[cfg(not(target_os = "linux"))]
    let mut all: Vec<Found> = Vec::new();
    let installed = places.roots.iter().flat_map(|root| {
        editor.folders.iter().flat_map(move |folder| {
            editor.clis.iter().flat_map(move |cli| {
                let base = root.join(folder);
                [
                    base.join("bin").join(cli),
                    base.join("resources").join("app").join("bin").join(cli),
                ]
            })
        })
    });
    let on_path = places
        .path
        .iter()
        .filter(|dir| dir.is_absolute())
        .flat_map(|dir| editor.clis.iter().map(move |cli| dir.join(cli)));
    for cli in installed.chain(on_path).filter(|cli| cli.is_file()) {
        let Some(root) = install_root(&cli, editor) else {
            continue;
        };
        if awaits_first_start(&places.home, &root) {
            continue;
        }
        let extensions = extensions_folder(&places.home, &root, editor);
        if !all.iter().any(|other| other.extensions == extensions) {
            all.push(Found {
                editor,
                extensions,
                cli,
            });
        }
    }
    all
}

/// The versions an editor lists as installed. `extensions.json` is its own
/// record: a removed extension's folder can stay until it restarts.
fn listed_versions(extensions: &Path, id: &str) -> Option<Vec<String>> {
    let bytes = std::fs::read(extensions.join("extensions.json")).ok()?;
    let list: Value = serde_json::from_slice(&bytes).ok()?;
    let versions = list
        .as_array()?
        .iter()
        .filter(|entry| {
            entry["identifier"]["id"]
                .as_str()
                .is_some_and(|listed| listed.eq_ignore_ascii_case(id))
        })
        .filter_map(|entry| entry["version"].as_str().map(str::to_owned))
        .collect();
    Some(versions)
}

/// Without that record, the folders, less those listed in `.obsolete`.
fn folder_versions(extensions: &Path, id: &str) -> Vec<String> {
    let obsolete: Value = std::fs::read(extensions.join(".obsolete"))
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or(Value::Null);
    let prefix = format!("{id}-");
    let Ok(entries) = std::fs::read_dir(extensions) else {
        return Vec::new();
    };
    entries
        .filter_map(Result::ok)
        .filter(|entry| entry.path().is_dir())
        .filter_map(|entry| entry.file_name().into_string().ok())
        .filter(|name| obsolete.get(name).is_none())
        .filter_map(|name| {
            let version = name.to_ascii_lowercase().strip_prefix(&prefix)?.to_owned();
            Some(version)
        })
        .collect()
}

fn installed_versions(extensions: &Path) -> Vec<String> {
    installed_versions_of(extensions, EXTENSION_ID)
}

fn installed_versions_of(extensions: &Path, id: &str) -> Vec<String> {
    listed_versions(extensions, id).unwrap_or_else(|| folder_versions(extensions, id))
}

/// The version this build carries, from the extension's own manifest.
fn bundled_version() -> Option<String> {
    let manifest: Value = serde_json::from_slice(PACKAGE_JSON).ok()?;
    manifest["version"].as_str().map(str::to_owned)
}

/// A folder may carry a platform after the version: `1.1.0-universal`.
fn is_version(installed: &str, bundled: &str) -> bool {
    installed == bundled || installed.starts_with(&format!("{bundled}-"))
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum State {
    Missing,
    Outdated,
    Current,
}

fn state_of(extensions: &Path, bundled: &str) -> State {
    let versions = installed_versions(extensions);
    if versions.is_empty() {
        State::Missing
    } else if versions.iter().any(|v| is_version(v, bundled)) {
        State::Current
    } else {
        State::Outdated
    }
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EditorStatus {
    id: &'static str,
    name: &'static str,
    state: State,
}

fn statuses(places: &Places, bundled: &str) -> Vec<EditorStatus> {
    EDITORS
        .iter()
        .filter_map(|editor| find(editor, places))
        .map(|found| EditorStatus {
            id: found.editor.id,
            name: found.editor.name,
            state: state_of(&found.extensions, bundled),
        })
        .collect()
}

#[derive(Debug, PartialEq, Eq)]
pub enum Failure {
    NotFound,
    Packaging,
    Refused,
    TimedOut,
    Other(String),
}

impl Failure {
    /// What Settings gets: a word it has a sentence for, or the system's own message.
    fn into_reason(self) -> String {
        match self {
            Failure::NotFound => "notFound".into(),
            Failure::Packaging => "packaging".into(),
            Failure::Refused => "refused".into(),
            Failure::TimedOut => "timedOut".into(),
            Failure::Other(reason) => reason,
        }
    }
}

fn write_vsix(path: &Path) -> Result<(), Failure> {
    let write = || -> Result<(), Box<dyn std::error::Error>> {
        let mut zip = zip::ZipWriter::new(std::fs::File::create(path)?);
        for (name, bytes) in VSIX_FILES {
            zip.start_file(name, zip::write::SimpleFileOptions::default())?;
            zip.write_all(bytes)?;
        }
        zip.finish()?.sync_all()?;
        Ok(())
    };
    write().map_err(|_| Failure::Packaging)
}

/// A folder of our own in temp, gone when the install is over.
struct WorkFolder(PathBuf);

impl WorkFolder {
    fn new() -> Result<Self, Failure> {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |elapsed| elapsed.subsec_nanos());
        let folder =
            std::env::temp_dir().join(format!("openbar-bridge-{}-{nanos}", std::process::id()));
        std::fs::create_dir_all(&folder).map_err(|_| Failure::Packaging)?;
        Ok(Self(folder))
    }
}

impl Drop for WorkFolder {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// Runs an editor's CLI hidden and gives up after `timeout`, so a CLI that
/// hangs never holds the button. Output goes nowhere: a pipe nobody reads
/// could block it, and a grandchild could keep one open past the exit.
fn run_cli(
    cli: &Path,
    args: &[&std::ffi::OsStr],
    folder: &Path,
    timeout: Duration,
) -> Result<(), Failure> {
    let mut command = Command::new(cli);
    command
        .args(args)
        .current_dir(folder)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        // CREATE_NO_WINDOW: no console flashes for the .cmd.
        command.creation_flags(0x0800_0000);
    }
    let mut child = command
        .spawn()
        .map_err(|error| Failure::Other(error.to_string()))?;
    let started = Instant::now();
    loop {
        match child.try_wait() {
            Ok(Some(status)) if status.success() => return Ok(()),
            Ok(Some(_)) => return Err(Failure::Refused),
            Ok(None) if started.elapsed() < timeout => {
                std::thread::sleep(Duration::from_millis(100));
            }
            Ok(None) => {
                end_tree(&mut child);
                return Err(Failure::TimedOut);
            }
            Err(error) => {
                end_tree(&mut child);
                return Err(Failure::Other(error.to_string()));
            }
        }
    }
}

fn end_tree(child: &mut std::process::Child) {
    // A .cmd shim's editor process outlives cmd.exe; the whole tree goes.
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let _ = Command::new("taskkill")
            .args(["/PID", &child.id().to_string(), "/T", "/F"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .creation_flags(0x0800_0000)
            .status();
    }
    let _ = child.kill();
    let _ = child.wait();
}

fn install_found(found: &Found, bundled: &str, timeout: Duration) -> Result<(), Failure> {
    let work = WorkFolder::new()?;
    let vsix = work.0.join("openbar-terminal-bridge.vsix");
    write_vsix(&vsix)?;
    run_cli(
        &found.cli,
        &[
            "--install-extension".as_ref(),
            vsix.as_os_str(),
            "--force".as_ref(),
        ],
        &work.0,
        timeout,
    )?;
    // Some CLIs exit 0 after only printing what went wrong.
    if state_of(&found.extensions, bundled) == State::Current {
        Ok(())
    } else {
        Err(Failure::Refused)
    }
}

fn install(id: &str, places: &Places, bundled: &str) -> Result<(), Failure> {
    let _one_at_a_time = WORK.lock().unwrap_or_else(|poison| poison.into_inner());
    let found = EDITORS
        .iter()
        .find(|editor| editor.id == id)
        .and_then(|editor| find(editor, places))
        .ok_or(Failure::NotFound)?;
    install_found(&found, bundled, INSTALL_TIMEOUT)?;
    change_record(|record| record.installed(id));
    Ok(())
}

/// The editors the extension has been seen in, and those the person took it
/// out of in Settings, kept in `ide-bridge.json` in the app's config folder.
/// An editor in `had` gets the extension back when something else removed it
/// (an uninstaller, a reinstall of an older Openbar); one in `removed` never.
#[derive(Debug, Default, PartialEq, Eq, serde::Deserialize, Serialize)]
#[serde(default)]
struct Record {
    had: Vec<String>,
    removed: Vec<String>,
}

impl Record {
    fn path() -> Option<PathBuf> {
        // Tests never touch the real config folder.
        if cfg!(test) {
            return None;
        }
        Some(crate::hooks::page_service::config_dir()?.join("ide-bridge.json"))
    }

    fn load(path: Option<&Path>) -> Self {
        path.and_then(|path| std::fs::read(path).ok())
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default()
    }

    fn save(&self, path: Option<&Path>) {
        let Some(path) = path else {
            return;
        };
        if let Some(folder) = path.parent() {
            let _ = std::fs::create_dir_all(folder);
        }
        if let Ok(bytes) = serde_json::to_vec_pretty(self) {
            let _ = std::fs::write(path, bytes);
        }
    }

    fn has(list: &[String], id: &str) -> bool {
        list.iter().any(|entry| entry == id)
    }

    /// The extension is in this editor, put there by anyone.
    fn seen(&mut self, id: &str) {
        if !Self::has(&self.had, id) {
            self.had.push(id.to_owned());
        }
    }

    /// The person installed it from Settings, which undoes an earlier Remove.
    fn installed(&mut self, id: &str) {
        self.seen(id);
        self.removed.retain(|entry| entry != id);
    }

    /// The person removed it in Settings.
    fn removed_by_person(&mut self, id: &str) {
        self.had.retain(|entry| entry != id);
        if !Self::has(&self.removed, id) {
            self.removed.push(id.to_owned());
        }
    }
}

/// What the app does for one editor at start: install the extension (true)
/// or leave it as it is. Never where the person removed it in Settings (even
/// if that Remove failed half way). Otherwise an outdated one is updated, and
/// a missing one comes back when only the extension's old name is left, or
/// when the editor had it.
fn wants_install(state: &State, legacy: bool, record: &Record, id: &str) -> bool {
    if Record::has(&record.removed, id) {
        return false;
    }
    match state {
        State::Current => false,
        State::Outdated => true,
        State::Missing => legacy || Record::has(&record.had, id),
    }
}

/// At every start: keeps the extension in each editor that should have it,
/// current, and in place of its old name (#510).
pub fn keep() {
    let (Some(places), Some(bundled)) = (Places::of_this_pc(), bundled_version()) else {
        return;
    };
    let path = Record::path();
    let _one_at_a_time = WORK.lock().unwrap_or_else(|poison| poison.into_inner());
    let mut record = Record::load(path.as_deref());
    let before = Record::load(path.as_deref());
    for found in EDITORS.iter().filter_map(|editor| find(editor, &places)) {
        let id = found.editor.id;
        let state = state_of(&found.extensions, &bundled);
        let legacy = !installed_versions_of(&found.extensions, LEGACY_EXTENSION_ID).is_empty();
        if wants_install(&state, legacy, &record, id) {
            let _ = install_found(&found, &bundled, INSTALL_TIMEOUT);
        }
        let now = state_of(&found.extensions, &bundled);
        if now != State::Missing {
            record.seen(id);
        }
        // The current one takes the old name's place, wherever both are.
        if legacy && now == State::Current {
            uninstall(&found, LEGACY_EXTENSION_ID, &places.home);
        }
    }
    if record != before {
        record.save(path.as_deref());
    }
}

fn uninstall(found: &Found, id: &str, home: &Path) {
    let _ = run_cli(
        &found.cli,
        &["--uninstall-extension".as_ref(), id.as_ref()],
        home,
        UNINSTALL_TIMEOUT,
    );
}

/// Takes the extension, under either name, out of one editor for the person
/// (Settings' Remove), who then keeps it out.
fn remove(id: &str, places: &Places) -> Result<(), Failure> {
    let _one_at_a_time = WORK.lock().unwrap_or_else(|poison| poison.into_inner());
    let all = EDITORS
        .iter()
        .find(|editor| editor.id == id)
        .map(|editor| find_all(editor, places))
        .unwrap_or_default();
    if all.is_empty() {
        return Err(Failure::NotFound);
    }
    // Kept out from now on, even if the editor's CLI fails half way.
    change_record(|record| record.removed_by_person(id));
    for found in &all {
        for extension in [EXTENSION_ID, LEGACY_EXTENSION_ID] {
            if !installed_versions_of(&found.extensions, extension).is_empty() {
                run_cli(
                    &found.cli,
                    &["--uninstall-extension".as_ref(), extension.as_ref()],
                    &places.home,
                    UNINSTALL_TIMEOUT,
                )?;
            }
        }
    }
    if all
        .iter()
        .all(|found| installed_versions(&found.extensions).is_empty())
    {
        Ok(())
    } else {
        Err(Failure::Refused)
    }
}

/// Whether the session's editor lacks the extension that registers its
/// terminals, so a reply has nowhere to go. An editor Openbar doesn't know
/// (or can't find) isn't said to lack it.
pub fn lacks_bridge(editor_id: &str) -> bool {
    Places::of_this_pc().is_some_and(|places| lacks_bridge_in(editor_id, &places))
}

/// A session names VS Code Insiders "vscode" too, so either of them having
/// the extension counts.
fn lacks_bridge_in(editor_id: &str, places: &Places) -> bool {
    let ids: &[&str] = if editor_id == "vscode" {
        &["vscode", "vscode-insiders"]
    } else {
        std::slice::from_ref(&editor_id)
    };
    let found: Vec<Found> = EDITORS
        .iter()
        .filter(|editor| ids.contains(&editor.id))
        .filter_map(|editor| find(editor, places))
        .collect();
    !found.is_empty()
        && found
            .iter()
            .all(|found| installed_versions(&found.extensions).is_empty())
}

/// The extension as it was named before Openbar had its own name.
const LEGACY_EXTENSION_ID: &str = "vorssaint.vorssaint-terminal-bridge";

/// Puts the current extension in each editor that had it under its old name,
/// then takes the old one out.
pub fn replace_legacy() {
    let (Some(places), Some(bundled)) = (Places::of_this_pc(), bundled_version()) else {
        return;
    };
    let _one_at_a_time = WORK.lock().unwrap_or_else(|poison| poison.into_inner());
    for found in EDITORS.iter().filter_map(|editor| find(editor, &places)) {
        if installed_versions_of(&found.extensions, LEGACY_EXTENSION_ID).is_empty() {
            continue;
        }
        if state_of(&found.extensions, &bundled) != State::Current {
            let _ = install_found(&found, &bundled, INSTALL_TIMEOUT);
        }
        let _ = run_cli(
            &found.cli,
            &[
                "--uninstall-extension".as_ref(),
                LEGACY_EXTENSION_ID.as_ref(),
            ],
            &places.home,
            UNINSTALL_TIMEOUT,
        );
    }
}

/// What the uninstaller takes away: the extension, under either name, in
/// every editor that has it, and the folder its windows register in.
pub fn remove_everywhere() {
    let Some(places) = Places::of_this_pc() else {
        return;
    };
    for found in EDITORS.iter().flat_map(|editor| find_all(editor, &places)) {
        for extension in [EXTENSION_ID, LEGACY_EXTENSION_ID] {
            if !installed_versions_of(&found.extensions, extension).is_empty() {
                uninstall(&found, extension, &places.home);
            }
        }
    }
    if let Some(folder) = super::bridge::folder() {
        let _ = std::fs::remove_dir_all(folder);
    }
}

#[tauri::command]
pub async fn ide_bridge_status() -> Vec<EditorStatus> {
    tauri::async_runtime::spawn_blocking(|| {
        let (Some(places), Some(bundled)) = (Places::of_this_pc(), bundled_version()) else {
            return Vec::new();
        };
        statuses(&places, &bundled)
    })
    .await
    .unwrap_or_default()
}

#[tauri::command]
pub async fn ide_bridge_install(id: String) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || {
        let places = Places::of_this_pc().ok_or(Failure::NotFound)?;
        let bundled = bundled_version().ok_or(Failure::Packaging)?;
        install(&id, &places, &bundled)
    })
    .await
    .map_err(|error| error.to_string())?
    .map_err(Failure::into_reason)
}

#[tauri::command]
pub async fn ide_bridge_remove(id: String) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || {
        let places = Places::of_this_pc().ok_or(Failure::NotFound)?;
        remove(&id, &places)
    })
    .await
    .map_err(|error| error.to_string())?
    .map_err(Failure::into_reason)
}

fn change_record(change: impl FnOnce(&mut Record)) {
    let path = Record::path();
    let mut record = Record::load(path.as_deref());
    change(&mut record);
    record.save(path.as_deref());
}

/// Each editor found and Openbar's extension in it, for a diagnostics file (#230).
pub(crate) fn editor_states() -> Vec<(String, String)> {
    let (Some(places), Some(bundled)) = (Places::of_this_pc(), bundled_version()) else {
        return Vec::new();
    };
    statuses(&places, &bundled)
        .into_iter()
        .map(|status| {
            let state = serde_json::to_value(&status.state)
                .ok()
                .and_then(|v| v.as_str().map(str::to_owned))
                .unwrap_or_else(|| "unknown".into());
            (status.name.to_string(), state)
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::io::Read;

    /// A throwaway PC with a home folder and one Programs folder.
    struct Pc {
        base: PathBuf,
    }

    impl Pc {
        fn new(name: &str) -> Self {
            let base = std::env::temp_dir()
                .join(format!("openbar-bridge-test-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&base);
            fs::create_dir_all(base.join("home")).unwrap();
            fs::create_dir_all(base.join("Programs")).unwrap();
            Self { base }
        }

        fn places(&self) -> Places {
            Places {
                home: self.base.join("home"),
                roots: vec![self.base.join("Programs")],
                path: Vec::new(),
            }
        }

        /// Files for an editor at `Programs/<folder>`; returns the install root.
        fn editor(&self, folder: &str, exe: &str, cli: &str) -> PathBuf {
            let root = self.base.join("Programs").join(folder);
            touch(&root.join(exe));
            touch(&root.join(cli));
            root
        }

        fn extension(&self, data_folder: &str, folder: &str) -> PathBuf {
            let path = self
                .base
                .join("home")
                .join(data_folder)
                .join("extensions")
                .join(folder);
            fs::create_dir_all(&path).unwrap();
            path
        }
    }

    impl Drop for Pc {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.base);
        }
    }

    fn touch(path: &Path) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, "").unwrap();
    }

    fn editor(id: &str) -> &'static Editor {
        EDITORS.iter().find(|e| e.id == id).unwrap()
    }

    #[test]
    fn manifests_agree_on_the_version() {
        let bundled = bundled_version().unwrap();
        let manifest = std::str::from_utf8(VSIX_FILES[1].1).unwrap();
        assert!(
            manifest.contains(&format!("Version=\"{bundled}\" Publisher=\"openbar\"")),
            "extension.vsixmanifest and package.json name different versions"
        );
    }

    #[test]
    fn the_vsix_has_the_layout_editors_read() {
        let pc = Pc::new("vsix");
        let path = pc.base.join("x.vsix");
        write_vsix(&path).unwrap();
        let mut archive = zip::ZipArchive::new(fs::File::open(&path).unwrap()).unwrap();
        let mut names: Vec<String> = archive.file_names().map(str::to_owned).collect();
        names.sort();
        assert_eq!(
            names,
            [
                "[Content_Types].xml",
                "extension.vsixmanifest",
                "extension/extension.js",
                "extension/package.json",
            ]
        );
        let mut package = String::new();
        archive
            .by_name("extension/package.json")
            .unwrap()
            .read_to_string(&mut package)
            .unwrap();
        assert!(package.contains("openbar-terminal-bridge"));
    }

    #[test]
    fn windsurf_is_found_under_its_new_name() {
        let pc = Pc::new("devin");
        let root = pc.editor("Devin", "Devin.exe", "bin/devin-desktop.cmd");
        assert!(!is_editor_folder(&root));
        fs::create_dir_all(root.join("resources/app")).unwrap();
        fs::write(
            root.join("resources/app/product.json"),
            r#"{"applicationName":"devin-desktop","dataFolderName":".devin"}"#,
        )
        .unwrap();
        assert!(is_editor_folder(&root));
        let places = pc.places();
        let devin = find(editor("windsurf"), &places).unwrap();
        assert_eq!(devin.cli, root.join("bin/devin-desktop.cmd"));
        assert_eq!(devin.extensions, places.home.join(".devin/extensions"));
    }

    #[test]
    fn devin_is_left_alone_until_it_has_copied_windsurf() {
        let pc = Pc::new("devin-first");
        let product = |root: &Path, product: &str| {
            fs::create_dir_all(root.join("resources/app")).unwrap();
            fs::write(root.join("resources/app/product.json"), product).unwrap();
        };
        let devin = pc.editor("Devin", "Devin.exe", "bin/devin-desktop.cmd");
        product(
            &devin,
            r#"{"dataFolderName":".devin","oldDataFolderName":".windsurf"}"#,
        );
        let places = pc.places();
        let cli = |found: Found| found.cli;
        // Nobody had Windsurf here: nothing to copy.
        assert!(find(editor("windsurf"), &places).is_some());
        // Windsurf was used, and Devin hasn't been opened since the update.
        pc.extension(".windsurf", "openbar.openbar-terminal-bridge-1.1.1");
        assert!(find(editor("windsurf"), &places).is_none());
        // Windsurf still installed is served meanwhile.
        let windsurf = pc.editor("Windsurf", "Windsurf.exe", "bin/windsurf.cmd");
        product(&windsurf, r#"{"dataFolderName":".windsurf"}"#);
        assert_eq!(
            find(editor("windsurf"), &places).map(cli),
            Some(windsurf.join("bin/windsurf.cmd"))
        );
        // Once Devin has been opened it comes first, and Remove finds both.
        pc.extension(".devin", "someone.else-1.0.0");
        let all = find_all(editor("windsurf"), &places);
        assert_eq!(
            all.into_iter().map(cli).collect::<Vec<_>>(),
            [
                devin.join("bin/devin-desktop.cmd"),
                windsurf.join("bin/windsurf.cmd")
            ]
        );
    }

    #[test]
    fn the_agent_app_is_no_editor_even_in_the_old_editors_folder() {
        let pc = Pc::new("agent-app");
        let root = pc.editor("Antigravity", "Antigravity.exe", "bin/antigravity.cmd");
        touch(&root.join("resources/app/product.json"));
        assert!(is_editor_folder(&root));
        touch(&root.join("resources/app.asar"));
        assert!(!is_editor_folder(&root));
    }

    #[test]
    fn nothing_listed_when_no_editor_is_here() {
        let pc = Pc::new("empty");
        // Data left behind by an editor since removed isn't an editor.
        pc.extension(".vscode", "openbar.openbar-terminal-bridge-1.0.0");
        assert!(statuses(&pc.places(), "1.1.0").is_empty());
    }

    #[test]
    fn finds_each_layout_and_its_data_folder() {
        let pc = Pc::new("layouts");
        pc.editor("Microsoft VS Code", "Code.exe", "bin/code.cmd");
        pc.editor("cursor", "Cursor.exe", "resources/app/bin/cursor.cmd");
        let ag = pc.editor(
            "Antigravity IDE",
            "Antigravity IDE.exe",
            "bin/antigravity-ide.cmd",
        );
        fs::create_dir_all(ag.join("resources/app")).unwrap();
        fs::write(
            ag.join("resources/app/product.json"),
            r#"{"dataFolderName":".antigravity-custom"}"#,
        )
        .unwrap();
        let places = pc.places();
        let code = find(editor("vscode"), &places).unwrap();
        assert_eq!(code.extensions, places.home.join(".vscode/extensions"));
        let cursor = find(editor("cursor"), &places).unwrap();
        assert_eq!(cursor.extensions, places.home.join(".cursor/extensions"));
        let antigravity = find(editor("antigravity"), &places).unwrap();
        assert_eq!(
            antigravity.extensions,
            places.home.join(".antigravity-custom/extensions")
        );
        assert!(find(editor("windsurf"), &places).is_none());
    }

    #[test]
    fn reads_the_data_folder_from_a_build_folder() {
        let pc = Pc::new("build-folder");
        let root = pc.editor("Windsurf", "Windsurf.exe", "bin/windsurf.cmd");
        fs::create_dir_all(root.join("2c33b50b16/resources/app")).unwrap();
        fs::write(
            root.join("2c33b50b16/resources/app/product.json"),
            r#"{"dataFolderName":".windsurf-next"}"#,
        )
        .unwrap();
        let places = pc.places();
        let found = find(editor("windsurf"), &places).unwrap();
        assert_eq!(
            found.extensions,
            places.home.join(".windsurf-next/extensions")
        );
    }

    #[test]
    fn a_data_folder_cannot_leave_the_home_folder() {
        let pc = Pc::new("escape");
        for name in ["../elsewhere", "a/b", "/abs", ""] {
            let root = pc.editor("Windsurf", "Windsurf.exe", "bin/windsurf.cmd");
            fs::create_dir_all(root.join("resources/app")).unwrap();
            fs::write(
                root.join("resources/app/product.json"),
                serde_json::json!({ "dataFolderName": name }).to_string(),
            )
            .unwrap();
            let places = pc.places();
            let found = find(editor("windsurf"), &places).unwrap();
            assert_eq!(found.extensions, places.home.join(".windsurf/extensions"));
        }
    }

    #[test]
    fn a_forks_code_cmd_on_path_is_not_vs_code() {
        let pc = Pc::new("fork");
        let cursor = pc.editor("cursor", "Cursor.exe", "resources/app/bin/code.cmd");
        let mut places = pc.places();
        places.path = vec![cursor.join("resources/app/bin")];
        assert!(find(editor("vscode"), &places).is_none());
    }

    #[test]
    fn finds_a_custom_install_through_path() {
        let pc = Pc::new("path");
        let root = pc.base.join("Tools").join("VS Code");
        touch(&root.join("Code.exe"));
        touch(&root.join("bin/code.cmd"));
        let mut places = pc.places();
        places.path = vec![PathBuf::from("relative"), root.join("bin")];
        let found = find(editor("vscode"), &places).unwrap();
        assert_eq!(found.cli, root.join("bin/code.cmd"));
    }

    #[test]
    fn states_follow_the_folders() {
        let pc = Pc::new("states");
        let extensions = pc.base.join("home/.vscode/extensions");
        assert_eq!(state_of(&extensions, "1.1.0"), State::Missing);
        pc.extension(".vscode", "other.extension-1.1.0");
        assert_eq!(state_of(&extensions, "1.1.0"), State::Missing);
        pc.extension(".vscode", "openbar.openbar-terminal-bridge-1.0.3");
        assert_eq!(state_of(&extensions, "1.1.0"), State::Outdated);
        // 1.1.0 isn't 1.1.01.
        pc.extension(".vscode", "openbar.openbar-terminal-bridge-1.1.01");
        assert_eq!(state_of(&extensions, "1.1.0"), State::Outdated);
        pc.extension(".vscode", "openbar.openbar-terminal-bridge-1.1.0-universal");
        assert_eq!(state_of(&extensions, "1.1.0"), State::Current);
    }

    #[test]
    fn a_folder_marked_obsolete_is_not_installed() {
        let pc = Pc::new("obsolete");
        let extensions = pc.base.join("home/.vscode/extensions");
        pc.extension(".vscode", "openbar.openbar-terminal-bridge-1.1.0");
        fs::write(
            extensions.join(".obsolete"),
            r#"{"openbar.openbar-terminal-bridge-1.1.0":true}"#,
        )
        .unwrap();
        assert_eq!(state_of(&extensions, "1.1.0"), State::Missing);
        fs::write(extensions.join(".obsolete"), "not json").unwrap();
        assert_eq!(state_of(&extensions, "1.1.0"), State::Current);
    }

    #[test]
    fn the_editors_own_list_outranks_the_folders() {
        let pc = Pc::new("listed");
        let extensions = pc.base.join("home/.vscode/extensions");
        // As VS Code leaves it: uninstalled, the folder still there, not in .obsolete.
        pc.extension(".vscode", "openbar.openbar-terminal-bridge-1.1.0");
        fs::write(extensions.join("extensions.json"), "[]").unwrap();
        assert_eq!(state_of(&extensions, "1.1.0"), State::Missing);

        fs::write(
            extensions.join("extensions.json"),
            r#"[{"identifier":{"id":"Openbar.Openbar-Terminal-Bridge"},"version":"1.0.3"},
                {"identifier":{"id":"other.extension"},"version":"1.1.0"}]"#,
        )
        .unwrap();
        assert_eq!(state_of(&extensions, "1.1.0"), State::Outdated);

        fs::write(
            extensions.join("extensions.json"),
            r#"[{"identifier":{"id":"openbar.openbar-terminal-bridge"},"version":"1.1.0"}]"#,
        )
        .unwrap();
        assert_eq!(state_of(&extensions, "1.1.0"), State::Current);

        // A list it can't read says nothing, so the folders decide.
        fs::write(extensions.join("extensions.json"), "{ broken").unwrap();
        assert_eq!(state_of(&extensions, "1.1.0"), State::Current);
    }

    #[test]
    fn an_unknown_editor_is_not_found() {
        let pc = Pc::new("unknown");
        assert_eq!(
            install("notepad", &pc.places(), "1.1.0"),
            Err(Failure::NotFound)
        );
        assert_eq!(
            install("vscode", &pc.places(), "1.1.0"),
            Err(Failure::NotFound)
        );
    }

    // The CLI paths run real scripts, so these are for the platforms the tests run on.
    #[cfg(unix)]
    mod cli {
        use super::*;
        use std::os::unix::fs::PermissionsExt;

        fn script(pc: &Pc, body: &str) -> PathBuf {
            let root = pc.editor("Microsoft VS Code", "Code.exe", "bin/code.cmd");
            let cli = root.join("bin/code.cmd");
            fs::write(
                &cli,
                format!("#!/bin/sh\n[ \"$1\" = --openbar-probe ] && exit 0\n{body}\n"),
            )
            .unwrap();
            fs::set_permissions(&cli, fs::Permissions::from_mode(0o755)).unwrap();
            // Another test's fork can hold the file open for a moment ("text file busy"):
            // it is run once, doing nothing, before anything relies on it.
            for _ in 0..200 {
                if std::process::Command::new(&cli)
                    .arg("--openbar-probe")
                    .status()
                    .is_ok()
                {
                    break;
                }
                std::thread::sleep(Duration::from_millis(5));
            }
            cli
        }

        #[test]
        fn install_reports_each_way_it_can_end() {
            let pc = Pc::new("cli");
            let extensions = pc.base.join("home/.vscode/extensions");

            script(&pc, "exit 3");
            assert_eq!(
                install("vscode", &pc.places(), "1.1.0"),
                Err(Failure::Refused)
            );

            // Exit 0 with nothing to show for it.
            script(&pc, "exit 0");
            assert_eq!(
                install("vscode", &pc.places(), "1.1.0"),
                Err(Failure::Refused)
            );

            // Gets the args and a .vsix that is really there.
            let done = extensions.join("openbar.openbar-terminal-bridge-1.1.0");
            script(
                &pc,
                &format!(
                    "[ \"$1\" = --install-extension ] && [ -s \"$2\" ] && [ \"$3\" = --force ] && mkdir -p '{}'",
                    done.display()
                ),
            );
            assert_eq!(install("vscode", &pc.places(), "1.1.0"), Ok(()));
            assert!(done.is_dir());
        }

        #[test]
        fn a_cli_that_hangs_is_given_up_on() {
            let pc = Pc::new("hang");
            let cli = script(&pc, "exec sleep 30");
            let started = Instant::now();
            let result = run_cli(&cli, &[], &pc.base, Duration::from_millis(200));
            assert_eq!(result, Err(Failure::TimedOut));
            assert!(started.elapsed() < Duration::from_secs(5));
        }

        #[test]
        fn a_cli_that_will_not_start_says_why() {
            let pc = Pc::new("nostart");
            let missing = pc.base.join("nothing.cmd");
            let result = run_cli(&missing, &[], &pc.base, Duration::from_secs(1));
            assert!(matches!(result, Err(Failure::Other(_))));
        }
    }

    #[test]
    fn reasons_are_words_settings_knows() {
        assert_eq!(Failure::NotFound.into_reason(), "notFound");
        assert_eq!(Failure::TimedOut.into_reason(), "timedOut");
        assert_eq!(
            Failure::Other("disk full".into()).into_reason(),
            "disk full"
        );
    }

    #[test]
    fn a_missing_extension_comes_back_only_where_it_belongs() {
        let mut record = Record::default();
        // Never seen, no old name: left alone.
        assert!(!wants_install(
            &State::Missing,
            false,
            &record,
            "antigravity"
        ));
        // Only the old name is there: the current one replaces it.
        assert!(wants_install(&State::Missing, true, &record, "antigravity"));
        // Seen before, then taken out by something else (an uninstaller).
        record.seen("antigravity");
        assert!(wants_install(
            &State::Missing,
            false,
            &record,
            "antigravity"
        ));
        // Removed by the person in Settings: stays out, old name or not.
        record.removed_by_person("antigravity");
        assert!(!wants_install(
            &State::Missing,
            false,
            &record,
            "antigravity"
        ));
        assert!(!wants_install(
            &State::Missing,
            true,
            &record,
            "antigravity"
        ));
        // Installed from Settings again: kept from then on.
        record.installed("antigravity");
        assert!(wants_install(
            &State::Missing,
            false,
            &record,
            "antigravity"
        ));
        // Outdated is updated, current left as it is.
        assert!(wants_install(
            &State::Outdated,
            false,
            &Record::default(),
            "vscode"
        ));
        // Not even outdated after a Remove whose uninstall failed.
        let mut removed = Record::default();
        removed.removed_by_person("vscode");
        assert!(!wants_install(&State::Outdated, false, &removed, "vscode"));
        assert!(!wants_install(
            &State::Current,
            true,
            &record,
            "antigravity"
        ));
    }

    #[test]
    fn a_session_lacks_the_bridge_only_when_its_editor_has_none() {
        let pc = Pc::new("lacks");
        pc.editor("Microsoft VS Code", "Code.exe", "bin/code.cmd");
        pc.editor(
            "Microsoft VS Code Insiders",
            "Code - Insiders.exe",
            "bin/code-insiders.cmd",
        );
        let places = pc.places();
        // An editor that isn't here isn't said to lack it.
        assert!(!lacks_bridge_in("cursor", &places));
        assert!(!lacks_bridge_in("zed", &places));
        assert!(lacks_bridge_in("vscode", &places));
        // The old name alone doesn't count.
        pc.extension(".vscode", "vorssaint.vorssaint-terminal-bridge-1.1.1");
        assert!(lacks_bridge_in("vscode", &places));
        // A session in Insiders is named "vscode" as well.
        pc.extension(".vscode-insiders", "openbar.openbar-terminal-bridge-1.1.1");
        assert!(!lacks_bridge_in("vscode", &places));
    }

    #[test]
    fn the_record_survives_a_round_trip_and_a_bad_file() {
        let folder =
            std::env::temp_dir().join(format!("openbar-bridge-record-{}", std::process::id()));
        let path = folder.join("ide-bridge.json");
        let mut record = Record::default();
        record.seen("cursor");
        record.seen("cursor");
        record.removed_by_person("vscode");
        record.save(Some(&path));
        assert_eq!(Record::load(Some(&path)), record);
        assert_eq!(record.had, ["cursor"]);
        fs::write(&path, b"not json").unwrap();
        assert_eq!(Record::load(Some(&path)), Record::default());
        assert_eq!(Record::load(None), Record::default());
        let _ = fs::remove_dir_all(&folder);
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn an_editor_installed_system_wide_is_found_by_its_command_on_path() {
        let pc = Pc::new("unix");
        let bin = pc.base.join("usr/bin");
        touch(&bin.join("code"));
        // The 1.x editor's package: the command links into the editor's folder.
        let old = pc.base.join("usr/share/antigravity");
        touch(&old.join("bin/antigravity"));
        touch(&old.join("resources/app/product.json"));
        std::os::unix::fs::symlink(old.join("bin/antigravity"), bin.join("antigravity")).unwrap();
        let mut places = pc.places();
        places.path = vec![PathBuf::from("relative"), bin.clone()];
        let code = find(editor("vscode"), &places).unwrap();
        assert_eq!(code.cli, bin.join("code"));
        assert_eq!(code.extensions, places.home.join(".vscode/extensions"));
        let antigravity = find(editor("antigravity"), &places).unwrap();
        assert_eq!(
            antigravity.extensions,
            places.home.join(".antigravity/extensions")
        );
        assert!(find(editor("windsurf"), &places).is_none());
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn renamed_editors_are_found_by_their_new_commands() {
        let pc = Pc::new("renamed");
        let bin = pc.base.join("usr/bin");
        let mut places = pc.places();
        places.path = vec![bin.clone()];
        // Google's agent app alone: its `antigravity` is the app, not an editor's command.
        let app = pc.base.join("opt/Antigravity/antigravity");
        touch(&app);
        touch(&pc.base.join("opt/Antigravity/resources/app.asar"));
        fs::create_dir_all(&bin).unwrap();
        std::os::unix::fs::symlink(&app, bin.join("antigravity")).unwrap();
        assert!(find(editor("antigravity"), &places).is_none());
        // The 1.x editor further down PATH is still found, and so is one a
        // package starts through a script of its own, as Arch's did.
        let old = pc.base.join("usr/local/bin");
        touch(&old.join("antigravity"));
        places.path.push(old.clone());
        let found = find(editor("antigravity"), &places).unwrap();
        assert_eq!(found.cli, old.join("antigravity"));
        assert_eq!(
            found.extensions,
            places.home.join(".antigravity/extensions")
        );
        // With the editor's own command there, that one is used.
        touch(&bin.join("antigravity-ide"));
        let found = find(editor("antigravity"), &places).unwrap();
        assert_eq!(found.cli, bin.join("antigravity-ide"));
        assert_eq!(
            found.extensions,
            places.home.join(".antigravity-ide/extensions")
        );
        assert!(lacks_bridge_in("antigravity", &places));
        pc.extension(
            ".antigravity-ide",
            "openbar.openbar-terminal-bridge-1.1.1-universal",
        );
        assert!(!lacks_bridge_in("antigravity", &places));
        // Windsurf before its new name, then Devin, which keeps the old command too.
        touch(&bin.join("windsurf"));
        let found = find(editor("windsurf"), &places).unwrap();
        assert_eq!(found.extensions, places.home.join(".windsurf/extensions"));
        touch(&bin.join("devin-desktop"));
        let found = find(editor("windsurf"), &places).unwrap();
        assert_eq!(found.cli, bin.join("devin-desktop"));
        assert_eq!(found.extensions, places.home.join(".devin/extensions"));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn an_editors_own_command_line_is_used_when_its_program_is_linked() {
        let pc = Pc::new("linked");
        let bin = pc.base.join("usr/bin");
        fs::create_dir_all(&bin).unwrap();
        let mut places = pc.places();
        places.path = vec![bin.clone()];
        // Arch's devin-desktop-bin links the program itself, not `bin/devin-desktop`.
        let devin = pc.base.join("opt/devin-desktop");
        touch(&devin.join("devin-desktop"));
        touch(&devin.join("bin/devin-desktop"));
        fs::create_dir_all(devin.join("resources/app")).unwrap();
        fs::write(
            devin.join("resources/app/product.json"),
            r#"{"dataFolderName":".devin","oldDataFolderName":".windsurf"}"#,
        )
        .unwrap();
        let link = |to: &str, name: &str| {
            std::os::unix::fs::symlink(devin.join(to), bin.join(name)).unwrap();
        };
        link("devin-desktop", "devin-desktop");
        let found = find(editor("windsurf"), &places).unwrap();
        assert_eq!(found.cli, devin.join("bin/devin-desktop"));
        assert_eq!(found.extensions, places.home.join(".devin/extensions"));
        // The `windsurf` its .deb keeps is Devin again, left alone as Devin is
        // until its first start.
        link("bin/devin-desktop", "windsurf");
        assert_eq!(find_all(editor("windsurf"), &places).len(), 1);
        fs::create_dir_all(places.home.join(".windsurf")).unwrap();
        assert!(find(editor("windsurf"), &places).is_none());
        pc.extension(".devin", "someone.else-1.0.0");
        assert!(find(editor("windsurf"), &places).is_some());
        // A package that keeps no `bin` starts the editor through its own script.
        fs::remove_dir_all(devin.join("bin")).unwrap();
        let found = find(editor("windsurf"), &places).unwrap();
        assert_eq!(found.cli, bin.join("devin-desktop"));
    }
}
