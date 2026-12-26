// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import SwiftUI

/// The pictures the agent made in the turn that ended (#659), for a
/// session's page: read when it shows them, and which one is open large.
/// The page keeps it, so a row scrolled away or drawn at the other size
/// reads nothing again.
@MainActor
final class NotchSessionPicturesModel: ObservableObject {
    @Published private(set) var pictures: [SessionPictures.Shown] = []
    @Published private(set) var open: Int?
    @Published fileprivate var grown = false
    @Published fileprivate var comparing = false
    @Published fileprivate var problem: String?
    @Published fileprivate var working = false
    @Published fileprivate var copied = false
    /// Where each thumbnail stands on the page: a picture grows from there and goes back.
    fileprivate var frames: [String: CGRect] = [:]
    /// The row came in once; drawn again, it doesn't fade in anew.
    fileprivate var arrived = false
    private var loaded: String?

    static let space = "session-page"

    /// What the pictures shown are of; nil while there are none to show.
    static func key(_ session: ClaudeSession, previews: Bool) -> String? {
        guard previews, let turn = SessionPictures.turn(of: session) else { return nil }
        return "\(session.id)|\(turn.timeIntervalSince1970)"
    }

    func load(_ session: ClaudeSession, key: String?) async {
        guard loaded != key else { return }
        loaded = key
        pictures = []
        frames = [:]
        arrived = false
        leave()
        guard key != nil else { return }
        let found = await SessionPictures.load(session)
        guard !Task.isCancelled else {
            if loaded == key { loaded = nil }
            return
        }
        if loaded == key { pictures = found }
    }

    /// The probe draws what it is handed.
    func show(_ pictures: [SessionPictures.Shown], of key: String?, open: Int? = nil, comparing: Bool = false) {
        loaded = key
        self.pictures = pictures
        self.open = open
        self.comparing = comparing
        grown = open != nil
        arrived = true
    }

    var picture: SessionPictures.Shown? { open.flatMap { pictures.indices.contains($0) ? pictures[$0] : nil } }

    /// The two that can lie on top of each other, while one of them is open.
    var pair: (before: Int, after: Int)? {
        guard let open, let pair = SessionPictures.beforeAfter(pictures.map { ($0.name, $0.pixels) }),
              pair.before == open || pair.after == open else { return nil }
        return pair
    }

    func show(_ index: Int, of session: ClaudeSession) {
        guard pictures.indices.contains(index) else { return }
        problem = nil
        copied = false
        comparing = false
        open = index
        let picture = pictures[index]
        Task {
            let now = await SessionPictures.check(picture, of: session)
            if let at = pictures.firstIndex(where: { $0.path == now.path }) { pictures[at] = now }
        }
    }

    func step(_ by: Int, of session: ClaudeSession) {
        guard let open, pictures.indices.contains(open + by) else { return }
        show(open + by, of: session)
    }

    /// Back to its thumbnail; at once where nothing should move.
    func close(moving: Bool = true) {
        guard open != nil else { return }
        guard moving else { return leave() }
        withAnimation(.easeIn(duration: 0.2), completionCriteria: .logicallyComplete) {
            grown = false
        } completion: { [self] in
            if !grown { leave() }
        }
    }

    private func leave() {
        open = nil
        grown = false
        comparing = false
        problem = nil
        working = false
        copied = false
    }
}

/// The turn's pictures in a row, all at one height; a click opens one large.
struct NotchSessionPicturesRow: View {
    let session: ClaudeSession
    @ObservedObject var model: NotchSessionPicturesModel
    /// The enlarged page's sizes.
    var large = false
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private var text: SessionPictureStrings { .forLanguage(l10n.language) }
    private var height: CGFloat { large ? 84 : 60 }

    var body: some View {
        if !model.pictures.isEmpty {
            VStack(alignment: .leading, spacing: large ? 7 : 4) {
                Text(text.title.uppercased())
                    .font(.system(size: large ? 11 : 9, weight: .semibold))
                    .tracking(large ? 0.8 : 0.6)
                    .foregroundStyle(.white.opacity(0.45))
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    ForEach(Array(model.pictures.enumerated()), id: \.element.id) { index, picture in
                        thumb(picture, at: index)
                            .opacity(appeared || model.arrived ? 1 : 0)
                            .animation(.easeOut(duration: reduceMotion ? 0.12 : 0.24).delay(reduceMotion ? 0 : Double(index) * 0.04),
                                       value: appeared)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { appeared = true }
            .onDisappear { model.arrived = true }
        }
    }

    /// In its own proportions; a very wide or tall one is cut.
    private func width(_ picture: SessionPictures.Shown) -> CGFloat {
        guard picture.image != nil, picture.pixels.height > 0 else { return height }
        return min(height * 2.4, max(40, height * picture.pixels.width / picture.pixels.height))
    }

    private func thumb(_ picture: SessionPictures.Shown, at index: Int) -> some View {
        let label = picture.image == nil ? "\(picture.name): \(text.gone)" : text.show(picture.name)
        return Button { model.show(index, of: session) } label: {
            Color.white.opacity(0.05)
                .overlay {
                    if let image = picture.image {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                    } else {
                        Image(systemName: "photo.badge.exclamationmark").font(.system(size: 16)).foregroundStyle(.white.opacity(0.55))
                    }
                }
                .frame(minWidth: 40, idealWidth: width(picture), maxWidth: width(picture))
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                // A hairline over the picture, so a white one has an edge.
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1) }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 8, lifts: false))
        .help(picture.image == nil ? "\(picture.name)\n\(text.gone)" : picture.name)
        .accessibilityLabel(label)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(NotchSessionPicturesModel.space)) } action: {
            model.frames[picture.id] = $0
        }
    }
}

extension View {
    /// The session's page under a picture opened large, which grows from its
    /// thumbnail and covers the page until it is closed.
    func sessionPictures(_ model: NotchSessionPicturesModel, of session: ClaudeSession, previews: Bool, large: Bool) -> some View {
        modifier(NotchSessionPicturesPage(model: model, session: session, previews: previews, large: large))
    }
}

private struct NotchSessionPicturesPage: ViewModifier {
    @ObservedObject var model: NotchSessionPicturesModel
    let session: ClaudeSession
    let previews: Bool
    let large: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let key = NotchSessionPicturesModel.key(session, previews: previews)
        content
            .accessibilityHidden(model.open != nil)
            .overlay {
                if model.open != nil {
                    NotchSessionPictureView(model: model, session: session, large: large)
                        .transition(.opacity)
                }
            }
            .coordinateSpace(name: NotchSessionPicturesModel.space)
            .sessionPageStep(model.open != nil) { model.close() }
            .task(id: key) { await model.load(session, key: key) }
    }
}

/// One of the turn's pictures large on the page, with what can be done with it.
struct NotchSessionPictureView: View {
    @ObservedObject var model: NotchSessionPicturesModel
    let session: ClaudeSession
    var large = false
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the line between before and after stands.
    @State private var split = 0.5
    @AccessibilityFocusState private var spoken: Bool

    private var text: SessionPictureStrings { .forLanguage(l10n.language) }
    private var sessionText: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }
    private static let barHeight: CGFloat = 32

    var body: some View {
        GeometryReader { space in
            let stage = CGRect(x: 0, y: Self.barHeight + 6, width: space.size.width,
                               height: max(40, space.size.height - 2 * (Self.barHeight + 6) - (note == nil ? 0 : 20)))
            ZStack(alignment: .topLeading) {
                // The page's own black, and it takes the clicks meant for what is under it.
                Color.black
                    .contentShape(Rectangle())
                    .onTapGesture { model.close(moving: !reduceMotion) }
                    .opacity(shown ? 1 : 0)
                if let picture = model.picture {
                    if picture.image == nil { gone(in: stage) } else { stagePicture(picture, in: stage) }
                }
                VStack(spacing: 0) {
                    bar
                    Spacer(minLength: 0)
                    if let note {
                        Label(note, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(model.problem == nil ? .white.opacity(0.7) : .orange)
                            .lineLimit(1)
                            .frame(height: 20)
                    }
                    foot
                }
                .opacity(shown ? 1 : 0)
                if model.pictures.count > 1 { steps(in: stage).opacity(shown ? 1 : 0) }
            }
        }
        .onAppear {
            spoken = true
            if reduceMotion { model.grown = true } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { model.grown = true }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { model.close(moving: !reduceMotion) }
    }

    private var shown: Bool { model.grown }
    private var note: String? { model.problem ?? (model.picture?.changed == true ? text.changed : nil) }

    // MARK: The picture

    private func fitted(_ pixels: CGSize, in stage: CGRect) -> CGRect {
        guard pixels.width > 0, pixels.height > 0 else { return stage }
        // Never larger than its own pixels: a small icon stays sharp.
        let own = CGFloat(1)
        let scale = min(own, stage.width / pixels.width, stage.height / pixels.height)
        let size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        return CGRect(x: stage.midX - size.width / 2, y: stage.midY - size.height / 2, width: size.width, height: size.height)
    }

    @ViewBuilder private func stagePicture(_ picture: SessionPictures.Shown, in stage: CGRect) -> some View {
        let whole = fitted(picture.pixels, in: stage)
        // From its thumbnail and back; one out of sight only fades.
        let small = reduceMotion ? nil : model.frames[picture.id].flatMap { $0.width > 0 && $0.midY > 0 ? $0 : nil }
        let frame = model.grown ? whole : small ?? whole
        Group {
            if model.comparing, let pair = model.pair, let before = model.pictures[pair.before].image,
               let after = model.pictures[pair.after].image {
                compare(before, after)
            } else if let image = picture.image {
                if picture.moves, model.grown, !reduceMotion {
                    NotchPlayingPicture(image: image)
                } else {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                        .frame(width: frame.width, height: frame.height)
                }
            }
        }
        .frame(width: frame.width, height: frame.height)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1).allowsHitTesting(false) }
        .position(x: frame.midX, y: frame.midY)
        .opacity(model.grown || small != nil ? 1 : 0)
        .id(picture.id)
        .transition(.opacity)
        .accessibilityElement(children: model.comparing ? .contain : .ignore)
        .accessibilityLabel(picture.name)
        .accessibilityAddTraits(.isImage)
        .accessibilityFocused($spoken)
    }

    private func gone(in stage: CGRect) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.badge.exclamationmark").font(.system(size: 22))
            Text(text.gone).font(.system(size: 12)).multilineTextAlignment(.center).frame(maxWidth: 320)
        }
        .foregroundStyle(.white.opacity(0.7))
        .position(x: stage.midX, y: stage.midY)
        .opacity(shown ? 1 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityFocused($spoken)
    }

    /// Two pictures on top of each other, with a line to drag between them.
    private func compare(_ before: NSImage, _ after: NSImage) -> some View {
        GeometryReader { space in
            let line = space.size.width * split
            ZStack(alignment: .topLeading) {
                Image(nsImage: after).resizable().interpolation(.high)
                Image(nsImage: before).resizable().interpolation(.high)
                    .mask(alignment: .leading) { Rectangle().frame(width: line) }
                HStack {
                    side(text.before)
                    Spacer()
                    side(text.after)
                }
                .padding(8)
                Rectangle().fill(.white).frame(width: 2).shadow(color: .black.opacity(0.6), radius: 2)
                    .overlay {
                        Circle().fill(.white).frame(width: 26, height: 26).shadow(color: .black.opacity(0.4), radius: 3)
                            .overlay { Image(systemName: "arrow.left.and.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.black.opacity(0.8)) }
                    }
                    .offset(x: line - 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                split = min(1, max(0, drag.location.x / max(1, space.size.width)))
            })
        }
        .accessibilityElement()
        .accessibilityLabel(text.compare)
        .accessibilityValue("\(Int((split * 100).rounded())) %")
        .accessibilityAdjustableAction { direction in
            split = min(1, max(0, split + (direction == .increment ? 0.1 : -0.1)))
        }
    }

    private func side(_ name: String) -> some View {
        Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(.black.opacity(0.65), in: Capsule())
            .accessibilityHidden(true)
    }

    // MARK: Around it

    private var bar: some View {
        HStack(spacing: 8) {
            Text(model.picture?.name ?? "")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.middle)
            if model.pictures.count > 1, let open = model.open {
                Text("\(open + 1) / \(model.pictures.count)")
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.65))
            }
            Spacer(minLength: 4)
            iconButton("xmark", sessionText.handoffBack) { model.close(moving: !reduceMotion) }
        }
        .frame(height: Self.barHeight)
    }

    private func steps(in stage: CGRect) -> some View {
        HStack {
            iconButton("chevron.left", text.previous) { model.step(-1, of: session) }
                .background(.black.opacity(0.55), in: Circle())
                .disabled(model.open == 0)
                .keyboardShortcut(.leftArrow, modifiers: [])
            Spacer()
            iconButton("chevron.right", text.next) { model.step(1, of: session) }
                .background(.black.opacity(0.55), in: Circle())
                .disabled(model.open == model.pictures.count - 1)
                .keyboardShortcut(.rightArrow, modifiers: [])
        }
        .padding(.horizontal, 4)
        .frame(width: stage.width, height: 32)
        .offset(y: stage.midY - 16)
    }

    private var foot: some View {
        // The words give way to their symbols where there is no room for both.
        ViewThatFits(in: .horizontal) {
            actions(named: true)
            actions(named: false)
        }
        .frame(height: Self.barHeight)
    }

    private func actions(named: Bool) -> some View {
        HStack(spacing: 4) {
            if model.picture?.image != nil {
                if model.pair != nil {
                    iconButton("rectangle.split.2x1", text.compare, on: model.comparing) {
                        withAnimation(.easeOut(duration: 0.15)) { model.comparing.toggle() }
                    }
                    .accessibilityAddTraits(model.comparing ? .isSelected : [])
                }
                Spacer(minLength: 4)
                action("arrow.up.forward.app", text.open, named: named, open)
                action(model.copied ? "checkmark" : "doc.on.doc", text.copy, named: named, copy)
                action("folder", text.reveal, named: named, reveal)
                replyButton
            }
        }
    }

    private var replyButton: some View {
        Button(action: reply) {
            Label(text.reply, systemImage: "arrowshape.turn.up.left.fill")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(.black.opacity(0.85))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 9))
        .disabled(model.working || model.comparing)
        .padding(.leading, 4)
    }

    private func action(_ symbol: String, _ title: String, named: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 14)
                if named { Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 9)
            .frame(minWidth: 32, minHeight: 32)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 9))
        .help(title)
        .accessibilityLabel(title)
    }

    private func iconButton(_ symbol: String, _ title: String, on: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(on ? .black.opacity(0.85) : .white.opacity(0.9))
                .frame(width: 32, height: 32)
                .background { if on { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.9)) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 9))
        .help(title)
        .accessibilityLabel(title)
    }

    // MARK: What it does

    /// The file as it is now: gone or changed into something else, it says so.
    private var file: URL? {
        guard let path = model.picture?.path, FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    private func open() {
        guard let file, NSWorkspace.shared.open(file) else { return model.problem = text.failed }
        model.close(moving: false)
    }

    private func reveal() {
        guard let file else { return model.problem = text.failed }
        NSWorkspace.shared.activateFileViewerSelecting([file])
        model.close(moving: false)
    }

    private func copy() {
        guard let image = model.picture?.image else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.writeObjects([image]) else { return model.problem = text.failed }
        model.problem = nil
        model.copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { model.copied = false }
    }

    /// A copy of the picture shown goes into the reply, where it can be drawn on.
    private func reply() {
        guard !model.working, let image = model.picture?.image, let path = model.picture?.path else { return }
        let service = ClaudeSessionService.shared
        guard (service.attachments[session.id]?.count ?? 0) < ClaudeImageAttachments.limit else { return model.problem = text.full }
        let changed = model.picture?.changed == true
        model.working = true
        model.problem = nil
        Task {
            let copy = await Task.detached(priority: .userInitiated) { () -> URL? in
                // The one on the page, also when its file is another by now.
                if !changed, let data = try? Data(contentsOf: URL(fileURLWithPath: path)), SessionPictures.isPicture(data) {
                    return ClaudeImageAttachments.save(data: data)
                }
                return image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?
                    .representation(using: .png, properties: [:]).flatMap(ClaudeImageAttachments.save(data:))
            }.value
            model.working = false
            guard let copy else { return model.problem = text.failed }
            service.attach([copy], to: session.id)
            model.close(moving: false)
            service.focusReply(session.id)
        }
    }
}

/// A GIF that plays while it is on the screen.
private struct NotchPlayingPicture: NSViewRepresentable {
    let image: NSImage

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        view.image = image
        // The page sets its size, not the picture.
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            view.setContentHuggingPriority(.defaultLow, for: axis)
            view.setContentCompressionResistancePriority(.defaultLow, for: axis)
        }
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        if view.image !== image { view.image = image }
    }
}
