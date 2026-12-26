// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! Editors on Linux: found by their command on PATH, with their data in the
//! home folder. Included by `hosts/bridge_installer.rs`, which keeps the types
//! it works with private; Windows looks under Programs instead.

use std::path::Path;

use super::{Editor, Found, Places};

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

/// Whether the command belongs to an editor: `<editor>/bin/<command>`, with
/// VS Code's product.json in the editor's folder. The agent app's
/// `antigravity` is the app itself, which would open for an extension.
fn is_editors(cli: &Path) -> bool {
    std::fs::canonicalize(cli)
        .ok()
        .and_then(|cli| Some(cli.parent()?.parent()?.join("resources/app/product.json")))
        .is_some_and(|product| product.is_file())
}

/// An editor installed system-wide: its command on PATH, its data in the home folder.
pub fn find_on_path<'a>(editor: &'a Editor, places: &Places) -> Option<Found<'a>> {
    names(editor.id).iter().find_map(|(command, data_folder)| {
        let cli = places
            .path
            .iter()
            .filter(|dir| dir.is_absolute())
            .map(|dir| dir.join(command))
            .find(|cli| cli.is_file())
            .filter(|cli| *command != "antigravity" || is_editors(cli))?;
        Some(Found {
            editor,
            extensions: places.home.join(data_folder).join("extensions"),
            cli,
        })
    })
}
