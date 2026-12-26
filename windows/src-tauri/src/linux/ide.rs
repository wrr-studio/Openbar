// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Editors on Linux: found by their command on PATH, with their data in the
//! home folder. Included by `hosts/bridge_installer.rs`, which keeps the types
//! it works with private; Windows looks under Programs instead.

use std::path::{Path, PathBuf};

use super::{Editor, Found, Places, data_folder};

/// The command and the data folder of an editor as its Linux builds name
/// them, the newest name first.
fn names(id: &str) -> &'static [(&'static str, &'static str)] {
    match id {
        "vscode" => &[("code", ".vscode")],
        "vscode-insiders" => &[("code-insiders", ".vscode-insiders")],
        "cursor" => &[("cursor", ".cursor")],
        // `antigravity` was the editor up to 1.x; now it is Google's agent app.
        "antigravity" => &[
            ("antigravity-ide", ".antigravity-ide"),
            ("antigravity", ".antigravity"),
        ],
        // Windsurf is now called Devin; its package keeps `windsurf` as a link.
        "windsurf" => &[("devin-desktop", ".devin"), ("windsurf", ".windsurf")],
        _ => &[],
    }
}

/// Whether the command is Google's agent app, which took over the name
/// `antigravity` and would open for an extension. Its `resources/app.asar`
/// is beside the program the command links to.
fn is_agent_app(program: &Path) -> bool {
    program
        .parent()
        .is_some_and(|folder| folder.join("resources/app.asar").is_file())
}

/// The editor's folder, from the program its command links to: usually
/// `<editor>/bin/<command>`, in some packages `<editor>/<command>`. None for
/// a package's own script in another place, which runs the editor's.
fn folder_of(program: &Path) -> Option<PathBuf> {
    program
        .ancestors()
        .skip(1)
        .take(2)
        .find(|folder| folder.join("resources/app/product.json").is_file())
        .map(Path::to_path_buf)
}

/// Whether Devin has yet to copy Windsurf. It offers that at its first start,
/// and never does once its command line has made its folders. So it is left
/// alone until then, and gets the extension with the rest.
fn awaits_first_start(home: &Path, root: &Path) -> bool {
    let (Some(new), Some(old)) = (
        data_folder(root, "dataFolderName"),
        data_folder(root, "oldDataFolderName"),
    ) else {
        return false;
    };
    let extensions = home.join(&new).join("extensions");
    new != old
        && home.join(old).is_dir()
        && (!extensions.is_dir() || extensions.join(".devin-migration-in-progress").exists())
}

/// Every editor of this kind installed system-wide, the newest name first:
/// its command on PATH, its data in the home folder.
pub fn all_on_path<'a>(editor: &'a Editor, places: &Places) -> Vec<Found<'a>> {
    let mut all: Vec<Found> = Vec::new();
    for (command, folder_name) in names(editor.id) {
        let found = places
            .path
            .iter()
            .filter(|dir| dir.is_absolute())
            .map(|dir| dir.join(command))
            .filter(|cli| cli.is_file())
            .find_map(|cli| {
                let program = std::fs::canonicalize(&cli).unwrap_or_else(|_| cli.clone());
                if is_agent_app(&program) {
                    return None;
                }
                let root = folder_of(&program);
                if root
                    .as_deref()
                    .is_some_and(|root| awaits_first_start(&places.home, root))
                {
                    return None;
                }
                let named = root
                    .as_deref()
                    .and_then(|root| data_folder(root, "dataFolderName"));
                Some(Found {
                    editor,
                    extensions: places
                        .home
                        .join(named.as_deref().unwrap_or(folder_name))
                        .join("extensions"),
                    // Arch's devin-desktop-bin links the editor's program, which
                    // opens a window whatever it is told: its command line is in `bin`.
                    cli: root
                        .map(|root| root.join("bin").join(command))
                        .filter(|own| own.is_file())
                        .unwrap_or(cli),
                })
            });
        // Devin's package keeps `windsurf` as a link: the same editor again.
        if let Some(found) = found
            && !all.iter().any(|other| other.extensions == found.extensions)
        {
            all.push(found);
        }
    }
    all
}
