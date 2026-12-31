// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// What a new worktree gets before its session starts (#639): the ignored
/// files copied into it and the setup command, on New session's options, and
/// the setup's output and answers on its row in the Scheduled list. The
/// service copies and runs (`WorktreeSetup`); this shows and asks. Kept in
/// step with WorktreeSetup.tsx on Windows and Linux.

// MARK: New session

/// A repository's worktree setup, read when a folder is picked and saved as
/// it changes.
@MainActor
final class NotchWorktreeSetupModel: ObservableObject {
    @Published private(set) var overview: WorktreeSetup.Overview?
    @Published var command = ""
    private var configHome: String?
    /// Answers come in the order they were asked; only the last one counts.
    private var asked = 0

    func load(_ folder: String?, configHome: String?) {
        asked += 1
        let turn = asked
        self.configHome = configHome
        overview = nil
        command = ""
        guard let folder else { return }
        ClaudeSessionService.shared.worktreeSetup(of: folder, configHome: configHome) { [weak self] found in
            guard let self, turn == self.asked else { return }
            self.overview = found
            self.command = found?.command ?? ""
        }
    }

    func save(copy: [String], command next: String) {
        guard var shown = overview else { return }
        asked += 1
        let turn = asked
        command = next
        // At once on the page; the files it matches follow with the answer.
        shown.copy = copy
        shown.command = WorktreeSetup.cleanedCommand(next)
        shown.suggested.removeAll(where: copy.contains)
        overview = shown
        ClaudeSessionService.shared.saveWorktreeSetup(shown.root, copy: copy, command: next, configHome: configHome) { [weak self] saved in
            guard let self, turn == self.asked else { return }
            self.overview = saved
        }
    }

    /// Saves a command still being typed: Start uses what the page shows.
    func settle() {
        guard let overview, WorktreeSetup.cleanedCommand(command) != overview.command else { return }
        save(copy: overview.copy, command: command)
    }
}

/// The copied files and the setup command, under the line that says a session gets a copy (`NotchFolderInUse`).
struct NotchWorktreeSetupOptions: View {
    @ObservedObject var setup: NotchWorktreeSetupModel
    let agent: ClaudeSessionProvider
    let text: NotchClaudeSessionStrings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var typing: Field?
    @State private var adding = false
    @State private var pattern = ""
    @State private var refused = false

    private enum Field { case pattern, command }

    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.34, dampingFraction: 0.84)
    }

    var body: some View {
        if let overview = setup.overview {
            if agent == .claude, overview.claudeHook {
                note(text.worktreeSetupClaudeHook)
                    .padding(.horizontal, 7)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    copyCard(overview)
                    commandCard(overview)
                }
                .fixedSize(horizontal: false, vertical: true)
                .animation(motion, value: overview)
                .animation(motion, value: adding)
                .onChange(of: overview.root) { _, _ in close() }
            }
        }
    }

    // MARK: Copied files

    private func copyCard(_ overview: WorktreeSetup.Overview) -> some View {
        let listed = !overview.shared.isEmpty || !overview.copy.isEmpty
        return card(help: text.worktreeCopyFilesHelp) {
            mark("doc.on.doc", on: listed)
            Text(text.worktreeCopyFiles)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
            Spacer(minLength: 4)
            if !overview.files.isEmpty {
                Text("\(overview.files.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .help(overview.files.prefix(30).joined(separator: "\n"))
            }
        } detail: {
            FlowLayoutLite(spacing: 4) {
                ForEach(Array(overview.shared.enumerated()), id: \.offset) { _, shared in
                    chip(shared, symbol: "doc.text", style: .shared)
                        .help("\(shared)\n\(text.worktreeCopyShared)")
                }
                ForEach(overview.copy, id: \.self) { own in
                    button(own, symbol: "xmark", style: .on, label: text.worktreeCopyRemove(own)) {
                        setup.save(copy: overview.copy.filter { $0 != own }, command: setup.command)
                    }
                }
                ForEach(overview.suggested, id: \.self) { offer in
                    button(offer, symbol: "plus", style: .offer, label: "\(text.worktreeCopyAdd): \(offer)") {
                        setup.save(copy: overview.copy + [offer], command: setup.command)
                    }
                }
                addChip
            }
            note(refused ? text.worktreeCopyRefused
                 : !overview.files.isEmpty ? SessionSchedule.namesLine(overview.files, total: overview.files.count)
                 : listed ? text.worktreeCopyFilesNoMatch : text.worktreeCopyFilesNone,
                 problem: refused)
        }
    }

    @ViewBuilder
    private var addChip: some View {
        if adding {
            TextField("", text: $pattern, prompt: Text(verbatim: "config/*.local.json"))
                .textFieldStyle(.plain)
                .font(.system(size: 10.5, design: .monospaced))
                .focused($typing, equals: .pattern)
                .frame(width: 130)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(.white.opacity(0.08), in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous)
                    .strokeBorder(refused ? Color(red: 1.0, green: 0.55, blue: 0.5) : agent.tint.opacity(0.5), lineWidth: 1))
                .onSubmit(add)
                .onExitCommand(perform: close)
                .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { typing = .pattern } }
                .onChange(of: pattern) { _, _ in refused = false }
                .onChange(of: typing) { before, now in if before == .pattern, now != .pattern, adding { add() } }
                .accessibilityLabel(text.worktreeCopyAdd)
                .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
        } else {
            Button { adding = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 26, height: 22)
                    .background(.white.opacity(0.06), in: Capsule(style: .continuous))
                    .contentShape(Capsule(style: .continuous))
                    .notchHitMargin(NotchHitArea(width: 26, height: 22))
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 11, hitArea: NotchHitArea(width: 26, height: 22)))
            .notchHitMarginGivenBack(NotchHitArea(width: 26, height: 22))
            .help(text.worktreeCopyAdd)
            .accessibilityLabel(text.worktreeCopyAdd)
        }
    }

    private func add() {
        guard !pattern.trimmingCharacters(in: .whitespaces).isEmpty else { return close() }
        guard let overview = setup.overview, let cleaned = WorktreeSetup.cleanedPattern(pattern) else {
            refused = true
            return
        }
        if !overview.copy.contains(cleaned) { setup.save(copy: overview.copy + [cleaned], command: setup.command) }
        close()
    }

    private func close() {
        adding = false
        pattern = ""
        refused = false
    }

    // MARK: Setup command

    private func commandCard(_ overview: WorktreeSetup.Overview) -> some View {
        let command = WorktreeSetup.cleanedCommand(setup.command)
        let offers = overview.commands.filter { $0.command != command }.prefix(3)
        return card(help: text.worktreeSetupCommandHelp) {
            mark("wrench.adjustable", on: !command.isEmpty)
            TextField(text.worktreeSetupCommand, text: $setup.command)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, design: .monospaced))
                .focused($typing, equals: .command)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .onSubmit { setup.settle() }
                .onChange(of: typing) { before, now in if before == .command, now != .command { setup.settle() } }
                .accessibilityLabel(text.worktreeSetupCommand)
        } detail: {
            if offers.isEmpty {
                note(text.worktreeSetupCommandHelp)
            } else {
                FlowLayoutLite(spacing: 4) {
                    ForEach(Array(offers)) { offer in
                        button(offer.command, symbol: "plus", style: .offer,
                               label: "\(offer.command)\n\(text.worktreeSetupFrom(offer.source))") {
                            setup.save(copy: overview.copy, command: offer.command)
                        }
                    }
                }
            }
        }
    }

    // MARK: Pieces

    private func card<Head: View, Detail: View>(help: String, @ViewBuilder head: () -> Head,
                                                @ViewBuilder detail: () -> Detail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) { head() }
                .help(help)
            detail()
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .festiveCard(cornerRadius: 14)
    }

    private func mark(_ symbol: String, on: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(on ? agent.tint : .white.opacity(0.55))
            .frame(width: 24, height: 24)
            .background(on ? agent.tint.opacity(0.18) : .white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? false : on)
            .accessibilityHidden(true)
    }

    private func note(_ line: String, problem: Bool = false) -> some View {
        Text(line)
            .font(.system(size: 10.5))
            .foregroundStyle(problem ? Color(red: 1.0, green: 0.55, blue: 0.5) : .white.opacity(0.5))
            .lineLimit(2)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
    }

    private enum ChipStyle { case shared, on, offer }

    private func button(_ title: String, symbol: String, style: ChipStyle, label: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) { chip(title, symbol: symbol, style: style) }
            .buttonStyle(NotchButtonStyle(cornerRadius: 11))
            .help(label)
            .accessibilityLabel(label)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    /// A pattern or a command; one found here and not used yet is dashed.
    private func chip(_ title: String, symbol: String, style: ChipStyle) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
            Text(title.count > 34 ? "\(title.prefix(33))…" : title)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .lineLimit(1)
        }
        .foregroundStyle(.white.opacity(style == .offer ? 0.62 : 0.92))
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(style == .on ? agent.tint.opacity(0.18) : .white.opacity(style == .shared ? 0.08 : 0), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous)
            .strokeBorder(style == .on ? agent.tint.opacity(0.4) : .white.opacity(style == .shared ? 0.1 : 0.22),
                          style: StrokeStyle(lineWidth: 1, dash: style == .offer ? [3, 3] : [])))
        .contentShape(Capsule(style: .continuous))
    }
}

// MARK: The setup's row

extension NotchSessionSchedule {
    /// What a setup's row says on its second line.
    static func setupNote(_ start: SessionSchedule.ScheduledStart, text: NotchClaudeSessionStrings) -> String {
        if start.state == .settingUp { return text.worktreeSettingUp(start.setup?.command ?? "") }
        switch start.reason.flatMap(SessionSchedule.SetupProblem.init) {
        case .copy: return text.worktreeSetupCopyFailed
        case .notRun: return text.worktreeSetupNotRun
        case .interrupted: return text.worktreeSetupInterrupted
        case nil: return start.setup?.code.map { text.worktreeSetupFailedCode(String($0)) } ?? text.worktreeSetupFailed
        }
    }
}

/// Under a setup's row: what was copied, the command's output, and, once it
/// failed, what to do.
struct NotchWorktreeSetupPanel: View {
    let start: SessionSchedule.ScheduledStart
    let tint: Color
    let text: NotchClaudeSessionStrings
    /// Start anyway, which the row does.
    let startAnyway: () -> Void
    @ObservedObject private var service = ClaudeSessionService.shared

    private static let end = "end"
    private var failed: Bool { start.state == .setupFailed }

    var body: some View {
        if let setup = start.setup {
            VStack(alignment: .leading, spacing: 6) {
                if setup.copiedCount > 0 {
                    files(text.worktreeSetupCopied(SessionSchedule.namesLine(setup.copied, total: setup.copiedCount)),
                          all: setup.copied, color: .white.opacity(0.55))
                }
                if !setup.missed.isEmpty {
                    files(text.worktreeSetupMissed(SessionSchedule.namesLine(setup.missed, total: setup.missed.count)),
                          all: setup.missed, color: Color(red: 1.0, green: 0.67, blue: 0.63))
                }
                if !setup.output.isEmpty { log(setup.output) }
                if failed { answers }
            }
            .padding(.leading, 28)
        }
    }

    private func files(_ line: String, all: [String], color: Color) -> some View {
        Text(line)
            .font(.system(size: 10.5))
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(all.joined(separator: "\n"))
    }

    private func printed(_ output: String) -> some View {
        Text(output)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(.white.opacity(failed ? 0.86 : 0.7))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }

    /// The end of what the command printed, followed as it grows: as tall as
    /// its text, up to a few lines.
    private func log(_ output: String) -> some View {
        printed(output)
            .frame(maxHeight: failed ? 104 : 64)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .accessibilityHidden(true)
            .overlay {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 0) {
                            printed(output).textSelection(.enabled)
                            Color.clear.frame(height: 0).id(Self.end)
                        }
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: output) { _, _ in reader.scrollTo(Self.end, anchor: .bottom) }
                }
            }
        .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text.worktreeSetupOutput)
    }

    private var answers: some View {
        HStack(spacing: 6) {
            pill(text.worktreeSetupTryAgain, symbol: "arrow.clockwise", prominent: true) { service.setUpAgain(start.id) }
            pill(text.worktreeSetupStartAnyway, symbol: "play.fill", prominent: false, action: startAnyway)
            Spacer(minLength: 4)
            pill(text.laterCancel, symbol: nil, prominent: false) { service.cancelScheduledStart(start.id) }
        }
    }

    private func pill(_ title: String, symbol: String?, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
                Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(prominent ? Color.black.opacity(0.85) : .white.opacity(0.85))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(prominent ? tint : .white.opacity(0.1), in: Capsule(style: .continuous))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 12))
        .help(title)
        .accessibilityLabel(title)
    }
}
