// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// "Send to session" under a screenshot (#659): a field for a few words,
/// typed or spoken, and the sessions it can go to with the likeliest picked.
/// The preview's window is light or dark with the Mac and the island always
/// dark, so everything here is drawn in the label color of where it is.
struct ScreenshotSendPanel: View {
    @ObservedObject var model: ScreenshotSendModel
    let embedded: Bool
    let addAnother: () -> Void
    @ObservedObject private var service = ClaudeSessionService.shared
    @ObservedObject private var voice = VoiceReplyRecorder.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsVoiceReplies) private var voiceReplies = true
    @FocusState private var focus: Input?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Input { case words, find }

    static let rowHeight: CGFloat = 32
    private static let rowSpacing: CGFloat = 2
    /// Four rows and the top of a fifth: the picture stays the largest thing here.
    static let listHeight: CGFloat = 150

    private var strings: SessionPictureStrings { .forLanguage(l10n.language) }
    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }
    private var recording: Bool { voice.isRecording(ScreenshotSendModel.voice) }
    private var tint: Color { (model.picked?.provider ?? .claude).tint }

    var body: some View {
        let targets = model.targets
        let shown = model.shown
        VStack(alignment: .leading, spacing: 6) {
            if !model.pictures.isEmpty { strip }
            wordsRow
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(embedded ? Color.orange : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -4)))
            }
            NotchVoiceReplyProblemLabel(id: ScreenshotSendModel.voice, ink: .primary, text: text, fontSize: 11)
            if targets.count > 1 { findRow }
            list(shown)
        }
        .frame(maxWidth: embedded ? 460 : .infinity)
        // Its own height whatever the window has right now, so it can be measured.
        .fixedSize(horizontal: false, vertical: true)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18), value: model.problem)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(strings.sendToSession)
        .onAppear { focus(.words) }
        .onChange(of: recording) { _, on in if !on { focus(.words) } }
        .onChange(of: model.working) { _, on in if !on { focus(.words) } }
        .onChange(of: model.problem) { _, problem in
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
    }

    /// Once the window has the keyboard, which it takes with the same press.
    private func focus(_ input: Input) {
        DispatchQueue.main.async { focus = input }
    }

    // MARK: Pictures

    private var strip: some View {
        HStack(spacing: 8) {
            ForEach(Array(model.pictures.enumerated()), id: \.element.id) { index, picture in
                Image(nsImage: picture.thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: min(72, max(26, picture.thumb.size.width / max(1, picture.thumb.size.height) * 36)), height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                    .accessibilityLabel(strings.attached + " \(index + 1)")
                    .overlay(alignment: .topTrailing) {
                        Button { model.remove(picture) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.75))
                                .frame(width: 32, height: 32, alignment: .topTrailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: 6, y: -6)
                        .disabled(model.working)
                        .screenshotSafeHelp(text.removeImage)
                        .accessibilityLabel("\(text.removeImage) \(index + 1)")
                    }
            }
            if !model.hasRoom {
                Text(strings.full).font(.system(size: 11)).foregroundStyle(quiet)
            }
        }
        .padding(.top, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(strings.attached)
    }

    // MARK: Words

    private var wordsRow: some View {
        HStack(spacing: 2) {
            Button(action: addAnother) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.75))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 9))
            .disabled(!model.canAddAnother || recording)
            .screenshotSafeHelp(strings.addAnother)
            .accessibilityLabel(strings.addAnother)

            TextField("", text: $model.words, prompt: Text(recording
                ? NotchVoiceReplyStrings.forLanguage(l10n.language).listening : strings.words).foregroundColor(quiet))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focus, equals: .words)
                .onSubmit { model.send() }
                // The words fill in by themselves while it listens.
                .disabled(recording || model.working || model.sent != nil)
                .accessibilityLabel(strings.words)
                .accessibilityValue([model.words, pickedName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
            if voiceReplies {
                NotchVoiceReplyButton(id: ScreenshotSendModel.voice, tint: tint, side: 30, ink: .primary) {
                    VoiceReplyRecorder.shared.toggle(model.voiceField)
                }
                .disabled(model.working || model.sent != nil)
                .frame(minWidth: 32, minHeight: 32)
            }
            Button { model.send() } label: {
                Group {
                    if model.working {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: model.sent == nil ? "arrow.up" : "checkmark").font(.system(size: 12, weight: .bold))
                    }
                }
                .foregroundStyle(model.ready ? Color.black.opacity(0.85) : .primary.opacity(0.45))
                .frame(width: 30, height: 30)
                .background(model.ready ? tint : .primary.opacity(0.08), in: Circle())
                .frame(width: 32, height: 32)
                .contentShape(Circle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 16))
            .disabled(!model.ready)
            .screenshotSafeHelp(sendTitle + "  (⏎)")
            .accessibilityLabel(sendTitle)
        }
        .padding(.horizontal, 2)
        .frame(height: 36)
        .fieldBackground(focused: focus == .words)
    }

    private var pickedName: String? {
        if model.pick == ScreenshotSendModel.newSession { return strings.newWithPicture }
        return model.picked.map(service.displayName)
    }

    private var sendTitle: String {
        if model.pick == ScreenshotSendModel.newSession { return strings.newWithPicture }
        return model.picked.map { strings.sendTo(service.displayName($0)) } ?? strings.sendToSession
    }

    private var quiet: Color { .primary.opacity(0.62) }

    // MARK: Sessions

    private var findRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .medium)).foregroundStyle(quiet)
                .accessibilityHidden(true)
            TextField("", text: $model.typed, prompt: Text(strings.find).foregroundColor(quiet))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focus, equals: .find)
                .onSubmit { model.send() }
                .accessibilityLabel(strings.find)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .fieldBackground(focused: focus == .find)
    }

    private func list(_ shown: [SessionSendTargets.Target]) -> some View {
        let empty = shown.isEmpty && !model.typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let rows = CGFloat(shown.count + (empty ? 1 : 0) + (ScreenshotSendModel.canStart ? 1 : 0))
        let whole = max(0, rows * Self.rowHeight + (rows - 1) * Self.rowSpacing)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Self.rowSpacing) {
                    ForEach(shown) { target in row(target).id(target.id) }
                    if empty {
                        Text(strings.noMatch)
                            .font(.system(size: 11.5))
                            .foregroundStyle(quiet)
                            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
                            .padding(.horizontal, 10)
                    }
                    if ScreenshotSendModel.canStart { newRow.id(ScreenshotSendModel.newSession) }
                }
            }
            .scrollIndicators(whole > Self.listHeight ? .automatic : .never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(whole, Self.listHeight))
            .onChange(of: model.pick, initial: true) { _, pick in
                guard let pick else { return }
                proxy.scrollTo(pick)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(strings.sessions)
    }

    private func row(_ target: SessionSendTargets.Target) -> some View {
        let session = target.session
        let name = service.displayName(session)
        let reason = target.block.map { $0 == .textOnly ? strings.textOnly : strings.asking }
        return ScreenshotSendRow(picked: model.pick == target.id, off: target.block == .textOnly, lit: model.sent?.id == target.id) {
            NotchSessionAgentGlyph(provider: session.provider, size: 13, working: false)
                .frame(width: 22, height: 22)
                // The marks are drawn for the island's black.
                .modifier(ScreenshotSendMarkBacking(embedded: embedded))
        } name: {
            Text(name)
        } detail: {
            Text(reason ?? (session.project == name ? "" : session.project))
        } act: {
            guard target.block != .textOnly else { return }
            model.choose(target.id)
            focus(.words)
        }
        .screenshotSafeHelp("\(session.provider.displayName) · \(name)")
        .accessibilityLabel([name, session.provider.displayName, reason ?? session.project].filter { !$0.isEmpty }.joined(separator: ", "))
        .disabled(model.working || model.sent != nil)
    }

    private var newRow: some View {
        ScreenshotSendRow(picked: model.pick == ScreenshotSendModel.newSession, off: false, lit: false) {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).frame(width: 22, height: 22)
        } name: {
            Text(strings.newWithPicture)
        } detail: {
            EmptyView()
        } act: {
            model.startNew()
        }
        .accessibilityLabel(strings.newWithPicture)
        .disabled(model.working || model.sent != nil)
    }
}

/// One session of the list: its agent's mark, its name and its project.
private struct ScreenshotSendRow<Mark: View, Name: View, Detail: View>: View {
    let picked: Bool
    let off: Bool
    let lit: Bool
    @ViewBuilder let mark: Mark
    @ViewBuilder let name: Name
    @ViewBuilder let detail: Detail
    let act: () -> Void
    @State private var hovered = false
    @State private var flash = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) {
                mark.opacity(off ? 0.45 : 1)
                name
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(off ? 0.5 : 0.95))
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 6)
                detail
                    .font(.system(size: 11))
                    .foregroundStyle(Color.primary.opacity(0.62))
                    .lineLimit(1)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(picked ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: ScreenshotSendPanel.rowHeight, maxHeight: ScreenshotSendPanel.rowHeight, alignment: .leading)
            .background(Color.primary.opacity(flash ? 0.42 : picked ? 0.15 : hovered && !off ? 0.07 : 0),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(picked ? .isSelected : [])
        // It lights up once as the picture goes there.
        .onChange(of: lit) { _, on in
            guard on, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.18)) { flash = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { withAnimation(.easeOut(duration: 0.5)) { flash = false } }
        }
    }
}

/// A dark tile behind an agent's mark in a light window.
private struct ScreenshotSendMarkBacking: ViewModifier {
    let embedded: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background(Color.black.opacity(embedded || scheme == .dark ? 0 : 0.82),
                           in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private extension View {
    func fieldBackground(focused: Bool) -> some View {
        background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(focused ? 0.45 : 0), lineWidth: 1))
    }
}
