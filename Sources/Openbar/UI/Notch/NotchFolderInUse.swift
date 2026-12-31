// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// New session, while another agent uses the folder picked (#686): the start
/// gets a copy of its own by itself, so this only says so. What the copy gets
/// is a click away, and so is sharing the folder for this one start. Kept in
/// step with FolderInUse.tsx on Windows and Linux.
struct NotchFolderInUse: View {
    /// The agent that uses the folder.
    let by: ClaudeSessionProvider
    /// The agent about to start.
    let agent: ClaudeSessionProvider
    @Binding var shared: Bool
    /// Whether what the copy gets shows. The page keeps it: once opened, it
    /// may no longer fit, and the page's scrolling copy starts anew.
    @Binding var open: Bool
    @ObservedObject var setup: NotchWorktreeSetupModel
    let text: NotchClaudeSessionStrings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.34, dampingFraction: 0.84)
    }

    private var said: String {
        String(format: shared ? text.folderShared : text.folderInUse, by.shortName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            line
            if open, !shared {
                NotchWorktreeSetupOptions(setup: setup, agent: agent, text: text)
                    .transition(.opacity.combined(with: .offset(y: -4)))
            }
        }
        .animation(motion, value: shared)
        .animation(motion, value: open)
    }

    private var line: some View {
        HStack(spacing: 8) {
            // The two agents, side by side or together.
            HStack(spacing: shared ? -6 : 4) {
                mark(by)
                mark(agent)
            }
            .accessibilityHidden(true)
            Text(said)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(shared)
                .transition(.opacity)
            if !shared, setup.overview != nil {
                settings.transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            NotchPillButton(title: shared ? text.separateFolder : text.shareFolder) {
                shared.toggle()
            }
            .fixedSize()
        }
        .padding(7)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .festiveCard(cornerRadius: 14)
        .help(text.folderInUseHelp)
    }

    private func mark(_ provider: ClaudeSessionProvider) -> some View {
        NotchSessionAgentGlyph(provider: provider, size: provider == .claude ? 11 : 10, working: false)
            .frame(width: 24, height: 24)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    /// Opens the copied files and the setup command under the line.
    private var settings: some View {
        let label = "\(text.worktreeCopyFiles), \(text.worktreeSetupCommand)"
        return Button { open.toggle() } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(open ? 0.92 : 0.5))
                .frame(width: 24, height: 24)
                .background(.white.opacity(open ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .notchHitMargin(NotchHitArea(width: 24, height: 24))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 7, hitArea: NotchHitArea(width: 24, height: 24)))
        .notchHitMarginGivenBack(NotchHitArea(width: 24, height: 24))
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(open ? .isSelected : [])
    }
}
