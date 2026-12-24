// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import SwiftUI

/// Settings › Sessions › Command line tool (#410): links `openbar` into the
/// PATH, or takes the link away, and says where it is or what went wrong.
struct CommandLineToolSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var state = CommandLineTool.State.notInstalled
    @State private var failure: CommandLineTool.Failure?
    @State private var working = false

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }
    private static let docs = URL(string: "https://github.com/wrr-studio/OpenBar/blob/main/docs/island-protocol.md")!

    var body: some View {
        SettingsFoldingCard(symbol: "terminal", title: text.cliTitle, state: status, warns: failure != nil,
                            anchor: .sessionsCommandLine) {
            HStack(spacing: 8) {
                if working { ProgressView().controlSize(.small) }
                switch state {
                case .installed(let path) where CommandLineTool.ownsLink(path):
                    Button(text.cliUninstall) { run(install: false) }
                case .installed:
                    // Homebrew's cask made it, and `brew uninstall` takes it away.
                    EmptyView()
                case .missing:
                    EmptyView()
                case .notInstalled, .occupied:
                    Button(text.cliInstall) { run(install: true) }
                }
            }
            .controlSize(.small)
            .disabled(working)
            .fixedSize()
        } content: {
            VStack(alignment: .leading, spacing: 6) {
                SettingsSubCaption(text.cliCaption)
                Link(text.cliDocs, destination: Self.docs)
                    .buttonStyle(.link)
                    .font(.caption)
            }
            .padding(.leading, settingsRowTextInset)
        }
        .onAppear(perform: refresh)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            refresh()
        }
    }

    private var status: String {
        if let failure {
            switch failure {
            case .missing: return text.cliMissing
            case .occupied(let path): return text.cliOccupied(path)
            case .cancelled: return text.cliCancelled
            case .other(let reason): return text.cliFailed(reason)
            }
        }
        switch state {
        case .installed(let path): return text.cliInstalled(path)
        case .occupied(let path): return text.cliOccupied(path)
        case .missing: return text.cliMissing
        case .notInstalled: return text.cliNotInstalled
        }
    }

    private func refresh() {
        guard !working else { return }
        state = CommandLineTool.state(bundled: CommandLineTool.bundled())
    }

    private func run(install: Bool) {
        working = true
        failure = nil
        let bundled = CommandLineTool.bundled()
        DispatchQueue.global(qos: .userInitiated).async {
            let failure: CommandLineTool.Failure? = install
                ? { if case .failure(let error) = CommandLineTool.install(bundled: bundled) { return error }; return nil }()
                : CommandLineTool.uninstall()
            let state = CommandLineTool.state(bundled: bundled)
            DiagnosticsLog.info("island-notices", "command line tool \(install ? "install" : "removal"): \(failure.map { "\($0)" } ?? "done")")
            DispatchQueue.main.async {
                self.failure = failure
                self.state = state
                self.working = false
            }
        }
    }
}
