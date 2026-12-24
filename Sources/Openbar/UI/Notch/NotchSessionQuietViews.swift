// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

import SwiftUI

/// Mute or hide a session or its folder (#310): the menu on its row and on its
/// page, the mark that says so, and the list's "3 hidden".
enum NotchSessionQuietActions {
    struct Entry: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let run: () -> Void
    }

    /// What the menu offers, by what already holds for the session.
    static func entries(_ session: ClaudeSession, text: NotchClaudeSessionStrings,
                        onHidden: (() -> Void)? = nil) -> (own: [Entry], folder: [Entry]) {
        let service = ClaudeSessionService.shared
        let own = session.quiet?.byFolder == false ? session.quiet?.mode : nil
        let rule = SessionQuiet.folderRule(of: session)
        func set(_ mode: SessionQuiet.Mode?) {
            service.setQuiet(session.id, mode)
            if mode == .hide { onHidden?() }
        }
        func folder(_ mode: SessionQuiet.Mode?) {
            SessionQuiet.setFolderRule(of: session, mode)
            service.syncWithPreferences()
            if mode == .hide { onHidden?() }
        }
        return (
            own: [
                own == .mute ? Entry(id: "unmute", title: text.quietUnmute, symbol: "bell") { set(nil) }
                    : Entry(id: "mute", title: text.quietMute, symbol: "bell.slash") { set(.mute) },
                own == .hide ? Entry(id: "unhide", title: text.quietUnhide, symbol: "eye") { set(nil) }
                    : Entry(id: "hide", title: text.quietHide, symbol: "eye.slash") { set(.hide) },
            ],
            folder: [
                rule == .mute ? Entry(id: "unmuteFolder", title: text.quietUnmuteFolder, symbol: "folder") { folder(nil) }
                    : Entry(id: "muteFolder", title: text.quietMuteFolder, symbol: "bell.slash") { folder(.mute) },
                rule == .hide ? Entry(id: "unhideFolder", title: text.quietUnhideFolder, symbol: "folder") { folder(nil) }
                    : Entry(id: "hideFolder", title: text.quietHideFolder, symbol: "folder.badge.minus") { folder(.hide) },
            ])
    }
}

/// The entries as menu items, for a context menu or a menu button.
struct NotchSessionQuietMenuItems: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    var onHidden: (() -> Void)? = nil

    var body: some View {
        let entries = NotchSessionQuietActions.entries(session, text: text, onHidden: onHidden)
        ForEach(entries.own) { entry in Button(entry.title, systemImage: entry.symbol, action: entry.run) }
        Divider()
        ForEach(entries.folder) { entry in Button(entry.title, systemImage: entry.symbol, action: entry.run) }
    }
}

/// The ⋯ in the page's band, beside rename and enlarge.
struct NotchSessionQuietMenuButton: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    /// The size of a queue row's clock, whose place it takes (#616).
    var compact = false
    var onHidden: (() -> Void)? = nil

    var body: some View {
        Menu {
            NotchSessionQuietMenuItems(session: session, text: text, onHidden: onHidden)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: compact ? 20 : 28, height: compact ? 18 : 28)
                .contentShape(RoundedRectangle(cornerRadius: compact ? 6 : 9, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(text.quietMenu)
        .accessibilityLabel(text.quietMenu)
    }
}

/// A small mark beside the name of a muted or hidden session.
struct NotchSessionQuietMark: View {
    let quiet: SessionQuiet.State
    let text: NotchClaudeSessionStrings
    var size: CGFloat = 9.5

    var body: some View {
        let label = quiet.mode == .hide ? text.quietHidden : quiet.byFolder ? text.quietMutedByFolder : text.quietMuted
        Image(systemName: quiet.mode == .hide ? "eye.slash" : "bell.slash")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white.opacity(0.5))
            .help(label)
            .accessibilityLabel(label)
    }
}

/// The list's last line: how many sessions are hidden, and the button that shows them.
struct NotchHiddenSessionsFooter: View {
    @ObservedObject private var service = ClaudeSessionService.shared
    let text: NotchClaudeSessionStrings

    var body: some View {
        let count = service.sessions.filter(\.isHidden).count
        if count > 0 {
            HStack(spacing: 6) {
                Image(systemName: "eye.slash").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
                Text(text.quietHiddenCount(count))
                Spacer(minLength: 8)
                Button {
                    service.showHidden.toggle()
                } label: {
                    Text(service.showHidden ? text.quietHideAgain : text.quietShowHidden)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(.white.opacity(0.1), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(NotchButtonStyle(cornerRadius: 11))
            }
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.55))
            .padding(.horizontal, 12)
            .padding(.top, 4)
        }
    }
}
