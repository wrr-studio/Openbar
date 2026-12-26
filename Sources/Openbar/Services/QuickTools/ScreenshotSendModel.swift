// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import Combine

/// A picture of the message being written: a small copy at once, and the
/// private file the agent reads as soon as it is written.
final class ScreenshotSendPicture: Identifiable {
    let id = UUID()
    let thumb: NSImage
    private let writing: Task<URL?, Never>

    init(_ capture: ScreenshotSelectionController.Capture) {
        let small = Self.small(capture.image)
        thumb = NSImage(cgImage: small, size: NSSize(width: CGFloat(small.width) / 2, height: CGFloat(small.height) / 2))
        // As Copy would give it: the Retina setting holds here too.
        let downscale = UserDefaults.standard.bool(forKey: DefaultsKey.screenshotDownscale)
        writing = Task.detached(priority: .userInitiated) {
            autoreleasepool {
                ScreenshotService.flatten(capture, downscaleTo1x: downscale)
                    .flatMap { ScreenshotRenderer.pngData(from: $0.image, scale: $0.scale) }
                    .flatMap(ClaudeImageAttachments.save(data:))
            }
        }
    }

    /// Its file; nil when it couldn't be written.
    func file() async -> URL? { await writing.value }

    /// A copy 88 pixels high at most, its proportions kept.
    static func small(_ image: CGImage, height: CGFloat = 88) -> CGImage {
        let size = CGSize(width: image.width, height: image.height)
        let scale = min(1, height / max(1, size.height), height * 4 / max(1, size.width))
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard scale < 1, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}

/// What a message has so far, while another picture is taken or this one is
/// drawn on.
struct ScreenshotSendDraft {
    var pictures: [ScreenshotSendPicture] = []
    var words = ""
    /// The session picked, which the next picture doesn't change.
    var pick: String?
}

/// "Send to session" under a screenshot (#659): the words, the sessions it can
/// go to and the one picked. The picture leaves the preview only for that
/// session, and only by Return or the button; whatever stands in the way is
/// said, and nothing is lost. SendPanel.tsx on Windows and Linux.
final class ScreenshotSendModel: ObservableObject {
    /// The list's last entry: a session of its own for the picture.
    static let newSession = "new-session"
    static let voice = "screenshot"

    /// The sessions the capture points at: the page open as it was taken,
    /// and those the captured window belongs to.
    struct Likely: Sendable {
        var open: String?
        var captured: [String] = []
    }

    @Published private(set) var isOpen = false
    @Published private(set) var pictures: [ScreenshotSendPicture]
    @Published var words: String {
        didSet {
            if words.count > NotchClaudeSessionsSupport.replyLimit { words = String(words.prefix(NotchClaudeSessionsSupport.replyLimit)) }
            if words != oldValue { problem = nil }
        }
    }
    @Published var typed = "" { didSet { if typed != oldValue { follow() } } }
    @Published private(set) var pick: String?
    @Published private(set) var problem: String?
    @Published private(set) var working = false
    /// The session it went to, by its name.
    @Published private(set) var sent: (id: String, name: String)?

    /// Told as the panel opens, closes or stops being busy, so the preview stays.
    var onChange: () -> Void = {}
    /// Told once the message went: the preview says so and closes.
    var onSent: (String) -> Void = { _ in }
    /// New session takes the pictures and the words.
    var onNew: ([URL], [NSImage], String) -> Void = { _, _, _ in }

    private let capture: ScreenshotSelectionController.Capture
    private let likely: Task<Likely, Never>?
    /// The preview's own picture, written once however often it is tried.
    private lazy var own = ScreenshotSendPicture(capture)
    /// Picked by hand, or before this preview: nothing found later moves it.
    private var chosen: Bool
    /// The session whose prompt already holds the words, unsent: again, and they'd go in twice.
    private var typedInto: String?
    private var gone = false
    private var service: ClaudeSessionService { .shared }
    private var strings: SessionPictureStrings { .forLanguage(L10n.shared.language) }
    private var sessionStrings: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(L10n.shared.language) }

    init(capture: ScreenshotSelectionController.Capture, likely: Task<Likely, Never>? = nil, draft: ScreenshotSendDraft? = nil) {
        self.capture = capture
        self.likely = likely
        pictures = draft?.pictures ?? []
        words = draft?.words ?? ""
        pick = draft?.pick
        chosen = draft?.pick != nil
        isOpen = draft != nil
        if draft != nil { pickInAdvance() }
    }

    // MARK: Who

    /// The button shows: Sessions is on, and there is a session to send to or one to start.
    static var isOffered: Bool {
        guard NotchClaudeSessionsSupport.isEnabled() else { return false }
        return canStart || !SessionSendTargets.targets(running).isEmpty
    }

    /// The sessions now; the probe lists its own.
    private static var running: [ClaudeSession] {
        #if OPENBAR_DEVELOPMENT
        if let sessions = SessionPicturesProbe.sessions { return sessions }
        #endif
        return ClaudeSessionService.shared.sessions
    }

    static var canStart: Bool {
        let service = ClaudeSessionService.shared
        return service.canStartSessions || service.canStartCodex
            || !service.startableAgents.isDisjoint(with: NotchClaudeSessionsSupport.shownAgents())
    }

    var targets: [SessionSendTargets.Target] { SessionSendTargets.targets(Self.running) }

    /// Those what is typed leaves.
    var shown: [SessionSendTargets.Target] {
        SessionSendTargets.filter(targets, typed: typed) { [service] in service.displayName($0) }
    }

    var picked: ClaudeSession? { targets.first { $0.id == pick }?.session }

    /// It can go now: something is picked, and nothing is under way.
    var ready: Bool {
        !working && sent == nil && pick != nil && typedInto != pick && !VoiceReplyRecorder.shared.isRecording(Self.voice)
    }

    var hasRoom: Bool { pictures.count < ClaudeImageAttachments.limit }
    /// Room for one more beside the preview's own.
    var canAddAnother: Bool { !working && sent == nil && pictures.count + 1 < ClaudeImageAttachments.limit }

    private func pickInAdvance() {
        guard !chosen else { return }
        let settle = { [weak self] (likely: Likely) in
            guard let self, !self.chosen else { return }
            let targets = self.targets
            self.pick = SessionSendTargets.pickedInAdvance(targets, open: likely.open, captured: likely.captured)
                ?? (targets.isEmpty && Self.canStart ? Self.newSession : nil)
        }
        settle(Likely())
        guard let likely else { return }
        Task { @MainActor in settle(await likely.value) }
    }

    func choose(_ id: String) {
        chosen = true
        guard pick != id else { return }
        pick = id
        // What was wrong with one session says nothing of the next.
        problem = nil
    }

    func move(by step: Int) {
        guard let next = SessionSendTargets.step(shown, from: pick, by: step, extra: Self.canStart ? [Self.newSession] : [])
        else { return }
        choose(next)
    }

    /// The pick follows what is left of the list, so Return never goes to one out of sight.
    private func follow() {
        guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let left = shown.filter { $0.block != .textOnly }
        if let first = left.first, !left.contains(where: { $0.id == pick }) { choose(first.id) }
    }

    // MARK: Open and closed

    func open() {
        guard !isOpen else { return }
        isOpen = true
        pickInAdvance()
        // Written while the words are typed, so sending has nothing to wait for.
        if hasRoom { _ = own }
        onChange()
    }

    /// Escape: a recording first, then the panel. False when neither was on.
    func stepBack() -> Bool {
        if VoiceReplyRecorder.shared.isRecording(Self.voice) { return VoiceReplyRecorder.shared.cancel() }
        guard isOpen, !working, sent == nil else { return isOpen }
        stopVoice()
        isOpen = false
        problem = nil
        onChange()
        return true
    }

    /// The preview is gone. A message still under way says how it ended.
    func previewClosed() {
        stopVoice()
        gone = true
    }

    private func tellAway(_ symbol: String, _ message: String) {
        if gone { QuickToolHUD.show(icon: symbol, message: message) }
    }

    /// The microphone closes with the preview.
    func stopVoice() {
        let voice = VoiceReplyRecorder.shared
        // The words said so far stay in the field.
        if voice.isRecording(Self.voice) { voice.end(.islandClosed) }
        if voice.problem(for: Self.voice) != nil { voice.clearProblem() }
    }

    func remove(_ picture: ScreenshotSendPicture) {
        guard !working else { return }
        pictures.removeAll { $0 === picture }
    }

    /// What the next preview goes on with: this picture too, or, `without`
    /// it, when it comes back itself.
    func setAside(withOwn: Bool) -> ScreenshotSendDraft {
        stopVoice()
        return ScreenshotSendDraft(pictures: withOwn && hasRoom ? pictures + [own] : pictures, words: words, pick: pick)
    }

    // MARK: Sending

    var voiceField: VoiceReplyRecorder.Field {
        VoiceReplyRecorder.Field(id: Self.voice, get: { [weak self] in self?.words ?? "" },
                                 set: { [weak self] in self?.words = $0 },
                                 send: { [weak self] in self?.words = $0; self?.send() })
    }

    func send() {
        guard !working, sent == nil, isOpen else { return }
        guard let pick else { problem = strings.pickFirst; return }
        if pick == Self.newSession { return startNew() }
        guard let target = targets.first(where: { $0.id == pick }) else { problem = strings.ended; return }
        guard typedInto != pick else { return }
        switch target.block {
        case .asking?: problem = NotchClaudeSessionFormat.problem(.waiting, text: sessionStrings); return
        case .textOnly?: problem = strings.textOnly; return
        case nil: break
        }
        prepare { urls, _ in
            self.service.send(self.words, to: target.session, images: urls) { failure in
                self.working = false
                if let failure {
                    if failure.leftTyped { self.typedInto = pick }
                    let problem = NotchClaudeSessionFormat.problem(failure, text: self.sessionStrings)
                    self.problem = problem
                    self.tellAway("exclamationmark.triangle", problem)
                    self.onChange()
                    return
                }
                let name = self.service.displayName(target.session)
                self.sent = (pick, name)
                self.tellAway("paperplane", self.strings.sentTo(name))
                self.onSent(name)
            }
        }
    }

    func startNew() {
        guard !working, sent == nil else { return }
        choose(Self.newSession)
        prepare { [weak self] urls, thumbs in
            guard let self else { return }
            self.working = false
            self.onNew(urls, thumbs, self.words.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// The message's pictures as files, this preview's last; says so when one can't be read.
    private func prepare(_ then: @escaping ([URL], [NSImage]) -> Void) {
        stopVoice()
        working = true
        problem = nil
        onChange()
        let all = hasRoom ? pictures + [own] : pictures
        // Held until it ends: the preview may close under way.
        Task { @MainActor in
            var urls: [URL] = []
            for picture in all { if let url = await picture.file() { urls.append(url) } }
            guard urls.count == all.count else {
                self.working = false
                self.problem = self.strings.cannotRead
                self.tellAway("exclamationmark.triangle", self.strings.cannotRead)
                self.onChange()
                return
            }
            then(urls, all.map(\.thumb))
        }
    }
}
