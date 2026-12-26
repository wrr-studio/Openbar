// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Drives the QR button, which appears after the capture is scanned so the
/// preview never waits on detection to show, and the buttons grayed out
/// because the after-capture action already did their work.
final class ScreenshotQuickPreviewModel: ObservableObject {
    @Published var qr: BarcodeDetector.Reading?
    @Published var disabledActions: Set<ScreenshotQuickPreviewController.Action> = []
    @Published var sharing = false
    @Published var sharedRecord: ScreenshotShareRecord?
    @Published var deletingShare = false
}

/// A transient capture preview that stays outside Command Tab and reflects
/// automatic Save or Copy work that may already have completed.
final class ScreenshotQuickPreviewController {
    enum Action {
        case edit
        case pin
        case copy
        case save
        case saveAndCopy
        case discard
    }

    let capture: ScreenshotSelectionController.Capture
    /// Send to session (#659), and what it has so far.
    let send: ScreenshotSendModel
    /// Takes another screenshot to go with this one.
    private let addAnother: () -> Void
    /// Opens the editor for the picture being sent; it comes back here.
    private let draw: () -> Void
    /// Measured as it is drawn; the preview grows by it.
    private var sendHeight: CGFloat = 0
    private var restingFrame: CGRect?
    private let strings: ScreenshotFeatureStrings
    private let defaultAction: ScreenshotDefaultAction
    /// Runs one action and reports which sub-actions actually happened —
    /// save-and-copy can succeed by halves, and only the done halves gray
    /// their buttons out. Empty means the action failed entirely.
    private let action: (Action) -> Set<Action>
    private let share: (ScreenshotShareDuration,
                        @escaping @MainActor (ScreenshotShareRecord?) -> Void) -> Void
    /// Writes the capture as it would be saved into a temporary file for the
    /// system share sheet.
    private let shareFile: () -> URL?
    private let shareAnchor = ShelfSharePickerAnchor.Anchor()
    private var systemSharing = false
    private let onClose: () -> Void
    private let model = ScreenshotQuickPreviewModel()
    private var panel: ScreenshotQuickPreviewPanel?
    private var keyMonitor: Any?
    private var dismissWork: DispatchWorkItem?
    private let baseDismissDuration: TimeInterval?
    private var autoDismissDuration: TimeInterval?
    private var closed = false
    private let presentationID = UUID()
    private var shownInNotch = false
    private var didStartPreview = false
    private var pointerInside = false

    var protectedWindowIDs: Set<CGWindowID> {
        guard let panel, panel.isVisible, panel.windowNumber > 0 else { return [] }
        return [CGWindowID(panel.windowNumber)]
    }

    init(capture: ScreenshotSelectionController.Capture,
         strings: ScreenshotFeatureStrings,
         defaultAction: ScreenshotDefaultAction,
         completedActions: Set<Action>,
         dismissInterval: TimeInterval?,
         send: ScreenshotSendModel,
         addAnother: @escaping () -> Void,
         draw: @escaping () -> Void,
         action: @escaping (Action) -> Set<Action>,
         share: @escaping (ScreenshotShareDuration,
                           @escaping @MainActor (ScreenshotShareRecord?) -> Void) -> Void,
         shareFile: @escaping () -> URL?,
         onClose: @escaping () -> Void) {
        self.capture = capture
        self.strings = strings
        self.defaultAction = defaultAction
        self.baseDismissDuration = dismissInterval
        self.autoDismissDuration = dismissInterval
        self.action = action
        self.share = share
        self.shareFile = shareFile
        self.onClose = onClose
        self.send = send
        self.addAnother = addAnother
        self.draw = draw
        model.disabledActions = completedActions.intersection([.save, .copy])
    }

    func show(inNotch: Bool = true) {
        guard panel == nil, !shownInNotch, !closed else { return }
        let wantsNotch = inNotch && NotchSupport.routes(.capture)
            && NotchService.shared.acceptsSystemFeedback
        let presentationPolicy = ScreenshotSupport.confirmationPreviewPresentationPolicy(
            dismissInterval: baseDismissDuration,
            writing: send.isOpen,
            defaults: .standard)
        let content = ScreenshotQuickPreviewView(
            image: Self.thumbnail(for: capture.image),
            strings: strings,
            model: model,
            send: send,
            openSend: { [weak self] in self?.openSend() },
            addAnother: { [weak self] in self?.addAnother() },
            sendHeightChanged: { [weak self] height in self?.sendHeightChanged(height) },
            perform: { [weak self] action in self?.perform(action) },
            dragItem: { [weak self] in
                guard let self else { return NSItemProvider() }
                return ScreenshotService.dragItemProvider(image: self.capture.image,
                                                          scale: self.capture.scale,
                                                          strings: self.strings)
                    ?? NSItemProvider()
            },
            share: { [weak self] duration in self?.performShare(duration) },
            systemShare: { [weak self] in self?.performSystemShare() },
            shareAnchor: shareAnchor,
            copySharedLink: { [weak self] in self?.copySharedLink() },
            deleteSharedLink: { [weak self] in self?.deleteSharedLink() },
            showQR: { [weak self] in self?.showQRResult() },
            copyText: { [weak self] in self?.copyText() },
            dismiss: { [weak self] in self?.close() },
            hoverChanged: { [weak self] inside in self?.hoverChanged(inside) },
            showsDismissButton: presentationPolicy.showsDismissButton,
            offersSend: ScreenshotSendModel.isOffered,
            embedded: wantsNotch)
        send.onChange = { [weak self] in self?.sendChanged() }
        send.onSent = { [weak self] name in self?.sentTo(name) }
        if wantsNotch, NotchService.shared.presentCapture(
            id: presentationID, content: AnyView(content), actions: AnyView(content.toolbar), height: currentSize.height,
            takeFocus: presentationPolicy.takesFocus,
            closeOnCollapse: presentationPolicy.closesOnCollapse,
            fallback: { [weak self] in
                guard let self else { return }
                self.shownInNotch = false
                self.pointerInside = false
                if let keyMonitor = self.keyMonitor { NSEvent.removeMonitor(keyMonitor) }
                self.keyMonitor = nil
                self.show(inNotch: false)
            },
            close: { [weak self] in self?.close() },
            hover: { [weak self] inside in self?.hoverChanged(inside) }) {
            shownInNotch = true
            if let window = NotchService.shared.presentationWindow { installKeyMonitor(for: window) }
            finishShowing()
            return
        }
        let host = NSHostingController(rootView: content.brandControlTint())
        // The window is sized here: growing with its content at once, it
        // couldn't grow downward from under the picture (#659).
        host.sizingOptions = []
        let size = currentSize
        let panel = ScreenshotQuickPreviewPanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.contentViewController = host
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary,
                                    .transient, .ignoresCycle]

        panel.setFrame(targetFrame, display: false)
        self.panel = panel
        installKeyMonitor(for: panel)
        panel.orderFrontRegardless()
        // On by default: leaving the keyboard behind after a capture is what
        // #1463 reported, since Command-C and Command-S did nothing until a
        // click. Taking it costs the caret in the app being typed into
        // (#1089), so persistent previews always leave focus where it was;
        // a click can still hand focus to the preview explicitly.
        if presentationPolicy.takesFocus {
            panel.makeKey()
        }
        finishShowing()
    }

    private func finishShowing() {
        if !didStartPreview {
            didStartPreview = true
            scanForQR()
        }
        scheduleAutoDismiss()
    }

    // MARK: Send to session (#659)

    private var keyWindow: NSWindow? { panel ?? (shownInNotch ? NotchService.shared.presentationWindow : nil) }

    /// The words are typed at once, so the press hands the keyboard over even
    /// where the preview came up without it.
    private func openSend() {
        guard !closed else { return }
        if send.isOpen {
            _ = send.stepBack()
            return
        }
        keyWindow?.makeKey()
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.22)) {
            send.open()
        }
    }

    /// Open, the preview stays until it is sent or closed.
    private func sendChanged() {
        guard !closed else { return }
        if send.isOpen {
            dismissWork?.cancel()
            dismissWork = nil
        } else {
            sendHeight = 0
            fit()
            scheduleAutoDismiss()
        }
    }

    private func sendHeightChanged(_ height: CGFloat) {
        guard !closed, send.isOpen, height > 0, abs(sendHeight - height) >= 0.5 else { return }
        sendHeight = height
        fit()
    }

    /// A capture called off leaves the island closed over a message being
    /// written: it opens again on it.
    func comeBack() {
        guard !closed, shownInNotch, !NotchService.shared.isCaptureVisible(id: presentationID) else { return }
        NotchService.shared.open(.captures, takeFocus: true)
    }

    /// The preview says where it went, long enough to be read, and closes.
    private func sentTo(_ name: String) {
        guard !closed else { return }
        AccessibilityNotification.Announcement(SessionPictureStrings.forLanguage(L10n.shared.language).sentTo(name)).post()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in self?.close() }
    }

    /// The keys of the panel: arrows through the list, Return sends, Escape
    /// steps back. Everything else is typed.
    private func handleSendKey(_ event: NSEvent, in window: NSWindow) -> Bool {
        // Candidates of an input method are picked with the same keys.
        if (window.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        switch Int(event.keyCode) {
        case kVK_DownArrow: send.move(by: 1)
        case kVK_UpArrow: send.move(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter: send.send()
        case kVK_Escape:
            return withAnimation(.easeOut(duration: 0.18)) { send.stepBack() }
        default: return false
        }
        return true
    }

    private func hoverChanged(_ inside: Bool) {
        pointerInside = inside
        dismissWork?.cancel()
        dismissWork = nil
        if !inside { scheduleAutoDismiss() }
    }

    /// Scans the full resolution capture off the main thread and reveals the
    /// QR button if a code is found. Silent when there is none, so a plain
    /// screenshot preview is untouched.
    private func scanForQR() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let image = self?.capture.image, let reading = BarcodeDetector.read(image) else { return }
            DispatchQueue.main.async {
                guard let self, !self.closed else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                    self.model.qr = reading
                }
            }
        }
    }

    /// Hands the code to the shared result panel, which spells out the
    /// content before anything is copied. The preview steps aside.
    private func showQRResult() {
        guard let reading = model.qr else { return }
        close()
        QRResultController.shared.show(reading: reading)
    }

    /// The screenshot is already available at full resolution, so OCR can
    /// begin without showing another capture surface.
    private func copyText() {
        guard !closed, AppFeature.screenOCR.isAvailable else { return }
        let image = capture.image
        close()
        // An after-capture copy landing during recognition would make the
        // clipboard newer than the text, which would then be dropped, so
        // recognition starts once that copy is in.
        ScreenshotService.shared.afterAutoCopy {
            ScreenTextService.shared.copyText(from: image)
        }
    }

    private static func thumbnail(for image: CGImage) -> CGImage {
        let maximumDimension: CGFloat = 1_200
        let longest = CGFloat(max(image.width, image.height))
        guard longest > maximumDimension else { return image }
        let factor = maximumDimension / longest
        let width = max(1, Int((CGFloat(image.width) * factor).rounded()))
        let height = max(1, Int((CGFloat(image.height) * factor).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    func close() {
        guard !closed else { return }
        closed = true
        send.previewClosed()
        dismissWork?.cancel()
        dismissWork = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        panel?.orderOut(nil)
        panel = nil
        if shownInNotch {
            shownInNotch = false
            NotchService.shared.removeCapture(id: presentationID)
        }
        onClose()
    }

    private func perform(_ requested: Action) {
        guard !closed else { return }
        // Keyboard shortcuts honor the grayed-out buttons: what the
        // after-capture action already did is not done twice.
        guard !model.disabledActions.contains(requested), !send.working, send.sent == nil else { return }
        // Edited while it is being sent, it comes back to be sent.
        if requested == .edit, send.isOpen { return draw() }
        dismissWork?.cancel()
        dismissWork = nil
        if requested == .edit {
            // Release the island's non-activating key panel before promoting
            // the app and constructing another SwiftUI window. Defer past the
            // button's current update rather than nesting editor layout in it.
            let action = action
            close()
            DispatchQueue.main.async { _ = action(requested) }
            return
        }
        guard !action(requested).isEmpty else {
            scheduleAutoDismiss()
            return
        }
        close()
    }

    func shareLink() {
        guard !closed, !model.deletingShare else { return }
        if model.sharedRecord != nil {
            copySharedLink()
        } else {
            performShare(.saved())
        }
    }

    /// The system share sheet: AirDrop, messages and every other target the
    /// Mac offers. The preview waits while the sheet is up, and a chosen
    /// target finishes it the way Copy does.
    private func performSystemShare() {
        guard !closed, !systemSharing else { return }
        dismissWork?.cancel()
        dismissWork = nil
        guard let url = shareFile() else {
            NSSound.beep()
            scheduleAutoDismiss()
            return
        }
        systemSharing = true
        let shown = shareAnchor.present([url]) { [weak self] chosen in
            guard let self else { return }
            self.systemSharing = false
            if chosen { self.close() } else { self.scheduleAutoDismiss() }
        }
        if !shown {
            systemSharing = false
            scheduleAutoDismiss()
        }
    }

    private func performShare(_ duration: ScreenshotShareDuration) {
        guard !closed, !model.sharing else { return }
        dismissWork?.cancel()
        dismissWork = nil
        model.sharing = true
        share(duration) { [weak self] record in
            guard let self, !self.closed,
                  AppFeature.screenshot.isAvailable,
                  UserDefaults.standard.bool(forKey: DefaultsKey.screenshotSharingEnabled) else {
                if let self, !self.closed {
                    self.model.sharing = false
                    self.scheduleAutoDismiss()
                }
                if let record {
                    Task { @MainActor in
                        try? await ScreenshotShareService.shared.delete(record)
                    }
                }
                return
            }
            self.model.sharing = false
            guard let record else {
                self.scheduleAutoDismiss()
                return
            }
            if self.copyLinkAndClose(record) { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                self.model.sharedRecord = record
            }
            self.autoDismissDuration = ScreenshotSupport.sharedPreviewDismissInterval(
                base: self.baseDismissDuration)
            self.resizePanel(showingLink: true)
            self.scheduleAutoDismiss()
        }
    }

    private func copySharedLink() {
        guard let record = model.sharedRecord else { return }
        dismissWork?.cancel()
        dismissWork = nil
        Task { @MainActor [weak self] in
            guard let self, !self.closed else { return }
            if !self.copyLinkAndClose(record) { self.scheduleAutoDismiss() }
        }
    }

    @MainActor
    private func copyLinkAndClose(_ record: ScreenshotShareRecord) -> Bool {
        let copied = ScreenshotSharingSupport.copyLink(
            record, using: ScreenshotShareService.shared.copy,
            dismiss: { self.close() })
        if copied {
            QuickToolHUD.show(icon: "link", message: strings.sharedHUD)
        } else {
            QuickToolHUD.show(icon: "link", message: strings.linkCopyFailedHUD)
            NSSound.beep()
        }
        return copied
    }

    private func deleteSharedLink() {
        guard let record = model.sharedRecord, !model.deletingShare else { return }
        dismissWork?.cancel()
        dismissWork = nil
        model.deletingShare = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await ScreenshotShareService.shared.delete(record)
                guard !self.closed else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    self.model.sharedRecord = nil
                    self.model.deletingShare = false
                }
                QuickToolHUD.show(icon: "link", message: self.strings.linkDeletedHUD)
                self.autoDismissDuration = self.baseDismissDuration
                self.resizePanel(showingLink: false)
            } catch {
                guard !self.closed else { return }
                self.model.deletingShare = false
                QuickToolHUD.show(icon: "link", message: self.strings.deleteFailedHUD)
                NSSound.beep()
            }
            self.scheduleAutoDismiss()
        }
    }

    /// Wider with one more button in its row, which longer languages already fill.
    fileprivate static func size(showingLink: Bool, offersSend: Bool) -> CGSize {
        CGSize(width: offersSend ? 394 : 350, height: showingLink ? 268 : 210)
    }

    private var currentSize: CGSize {
        var size = Self.size(showingLink: model.sharedRecord != nil, offersSend: ScreenshotSendModel.isOffered)
        if send.isOpen, sendHeight > 0 { size.height += sendHeight + 10 }
        return size
    }

    /// Where the window goes: its usual place, grown downward from there for Send to session.
    private var targetFrame: CGRect {
        let base = Self.size(showingLink: model.sharedRecord != nil, offersSend: ScreenshotSendModel.isOffered)
        let resting = restingFrame ?? previewFrame(for: base)
        restingFrame = resting
        let size = currentSize
        guard size.height > resting.height else { return resting }
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: resting.midX, y: resting.midY)) }
        return ScreenshotSupport.grownPreviewFrame(resting, to: size,
                                                   visibleFrame: (screen?.visibleFrame ?? NSScreen.pointerVisibleFrame).insetBy(dx: 10, dy: 10))
    }

    private func previewFrame(for size: CGSize) -> CGRect {
        let pointer = NSEvent.mouseLocation
        let screens = NSScreen.screens.map { (frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let visibleFrame = ScreenshotSupport.quickPreviewVisibleFrame(
            anchor: capture.anchorRect,
            pointer: pointer,
            screens: screens,
            fallback: NSScreen.pointerVisibleFrame)
        let storedPosition = UserDefaults.standard.string(
            forKey: DefaultsKey.screenshotPreviewPosition) ?? ""
        let position = ScreenshotSupport.QuickPreviewPosition(rawValue: storedPosition)
            ?? .automatic
        // With an after-capture action the preview is just a confirmation,
        // so it sits quietly in the corner and leaves sooner, instead of
        // popping up next to the selection and waiting.
        let effectivePosition: ScreenshotSupport.QuickPreviewPosition =
            position == .automatic && defaultAction != .none
                ? .bottomRight
                : position
        return ScreenshotSupport.quickPreviewFrame(
            size: size,
            anchor: capture.anchorRect,
            pointer: pointer,
            visibleFrame: visibleFrame,
            position: effectivePosition)
    }

    /// A link has its own row, and the window finds its place anew with it.
    private func resizePanel(showingLink: Bool) {
        restingFrame = nil
        fit()
    }

    private func fit() {
        if shownInNotch {
            NotchService.shared.updateCaptureHeight(id: presentationID, height: currentSize.height)
            return
        }
        panel?.setFrame(targetFrame, display: true,
                        animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func scheduleAutoDismiss() {
        guard !closed, !pointerInside, !systemSharing, !model.sharing, !model.deletingShare, !send.isOpen,
              let dismissDuration = autoDismissDuration
        else { return }
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.close() }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + dismissDuration, execute: work)
    }

    private func installKeyMonitor(for panel: NSPanel) {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self, !self.closed, let panel, panel.isVisible, event.window === panel,
                  !self.shownInNotch || NotchService.shared.isCaptureVisible(id: self.presentationID),
                  panel.attachedSheet == nil, !ShortcutCapture.isCapturing else { return event }
            if self.send.isOpen, self.handleSendKey(event, in: panel) { return nil }
            guard !(panel.firstResponder is NSText) else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let key = Int(event.keyCode)
            if flags.intersection([.command, .option, .shift, .control]) == .command {
                let text = event.charactersIgnoringModifiers?.folding(
                    options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                let letter = text?.count == 1 ? text?.first : nil
                let isLatinLetter = letter.map { $0.isASCII && $0.isLetter } ?? false
                if isLatinLetter ? letter == "w" : key == kVK_ANSI_W {
                    self.close()
                    return nil
                }
            }
            if flags.contains(.command) {
                switch key {
                case kVK_ANSI_C:
                    self.perform(.copy)
                    return nil
                case kVK_ANSI_S:
                    self.perform(.save)
                    return nil
                case kVK_Delete, kVK_ForwardDelete:
                    self.perform(.discard)
                    return nil
                default:
                    return event
                }
            }
            // While a message is written, a letter or Delete is never a command.
            guard flags.isDisjoint(with: [.command, .control, .option]), !self.send.isOpen else { return event }
            switch key {
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_ANSI_E:
                self.perform(.edit)
                return nil
            case kVK_Delete, kVK_ForwardDelete:
                self.perform(.discard)
                return nil
            case kVK_Escape:
                // Escape only dismisses. Before the after-capture actions it
                // was equivalent to discard; now a discard can delete a file
                // the HUD just announced as saved, and "make this popup go
                // away" must never do that. Deleting stays on Trash and ⌫.
                self.close()
                return nil
            default:
                return event
            }
        }
    }
}

private final class ScreenshotQuickPreviewPanel: OverlayPanel {
    override var canBecomeKey: Bool { true }

    /// The preview shows up unasked for, so presenting it leaves the keyboard
    /// where it was unless the person opted in, and a click is what hands it
    /// over. Its shortcuts read a local monitor, and that monitor is delivered
    /// nothing until this panel is key. The hand-off sits in `sendEvent`
    /// rather than `mouseDown` because the hosted SwiftUI content answers a
    /// press on a button itself, and a window's `mouseDown` never runs for the
    /// clicks a view has taken.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow {
            makeKey()
        }
        super.sendEvent(event)
    }
}

private struct ScreenshotQuickPreviewView: View {
    let image: CGImage
    let strings: ScreenshotFeatureStrings
    @ObservedObject var model: ScreenshotQuickPreviewModel
    @ObservedObject var send: ScreenshotSendModel
    let openSend: () -> Void
    let addAnother: () -> Void
    let sendHeightChanged: (CGFloat) -> Void
    @ObservedObject private var featureRuntime = FeatureRuntime.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let perform: (ScreenshotQuickPreviewController.Action) -> Void
    let dragItem: () -> NSItemProvider
    let share: (ScreenshotShareDuration) -> Void
    let systemShare: () -> Void
    let shareAnchor: ShelfSharePickerAnchor.Anchor
    let copySharedLink: () -> Void
    let deleteSharedLink: () -> Void
    let showQR: () -> Void
    let copyText: () -> Void
    let dismiss: () -> Void
    let hoverChanged: (Bool) -> Void
    let showsDismissButton: Bool
    let offersSend: Bool
    var embedded = false
    var actionsOnly = false
    var toolbar: Self {
        var view = self
        view.actionsOnly = true
        return view
    }
    @AppStorage(DefaultsKey.screenshotSharingEnabled) private var sharingEnabled = true

    var body: some View {
        if actionsOnly { actionBar }
        else { preview }
    }

    private var actionBar: some View {
        HStack(spacing: embedded ? 2 : 5) {
            if offersSend { sendButton }
            Button {
                perform(.discard)
            } label: {
                Image(systemName: "trash")
                    .frame(width: embedded ? 28 : 22, height: embedded ? 28 : 18)
            }
            .modifier(ScreenshotPreviewActionStyle(embedded: embedded))
            .controlSize(.small)
            .screenshotSafeHelp("\(strings.discardConfirm)  (⌫)")
            .accessibilityLabel(strings.discardConfirm)
            if model.qr != nil {
                qrControl
                    .transition(.scale.combined(with: .opacity))
            }
            // The floating preview shows Copy text on its thumbnail.
            if embedded, featureRuntime.isAvailable(.screenOCR) {
                textControl
            }
            actionButton(symbol: "square.and.arrow.down",
                         title: strings.saveButton,
                         shortcut: "⌘S",
                         disabled: model.disabledActions.contains(.save)) {
                perform(.save)
            }
            actionButton(symbol: "doc.on.doc",
                         title: strings.copyButton,
                         shortcut: "⌘C",
                         disabled: model.disabledActions.contains(.copy)) {
                perform(.copy)
            }
            if embedded {
                Button(action: systemShare) {
                    Image(systemName: "square.and.arrow.up").frame(width: 28, height: 28)
                }
                .modifier(ScreenshotPreviewActionStyle(embedded: true))
                .controlSize(.small)
                .background(ShelfSharePickerAnchor(anchor: shareAnchor))
                .screenshotSafeHelp(strings.shareButton)
                .accessibilityLabel(strings.shareButton)
            }
            if sharingEnabled, ScreenshotSharingSupport.isAvailable(), model.sharedRecord == nil {
                shareMenu
            }
            if !embedded { Spacer(minLength: 4) }
            if embedded {
                Button {
                    perform(.pin)
                } label: {
                    Image(systemName: "pin").frame(width: 28, height: 28)
                }
                .modifier(ScreenshotPreviewActionStyle(embedded: true))
                .controlSize(.small)
                .screenshotSafeHelp(strings.pinButton)
                .accessibilityLabel(strings.pinButton)
            }
            Button { perform(.edit) } label: {
                if embedded { Image(systemName: "pencil").frame(width: 28, height: 28) }
                else { Text(strings.editButton) }
            }
            .accessibilityLabel(editTitle)
            .modifier(ScreenshotPreviewActionStyle(embedded: embedded, prominent: true))
            .controlSize(.small)
            .screenshotSafeHelp(send.isOpen ? editTitle : "\(strings.editButton)  (⏎)")
        }
    }

    /// Send to session (#659), the first of the row.
    private var sendButton: some View {
        let title = SessionPictureStrings.forLanguage(L10n.shared.language).sendToSession
        return Button(action: openSend) {
            Image(systemName: send.isOpen ? "paperplane.fill" : "paperplane")
                .frame(width: embedded ? 28 : 22, height: embedded ? 28 : 18)
        }
        .modifier(ScreenshotPreviewActionStyle(embedded: embedded))
        .controlSize(.small)
        .disabled(send.working || send.sent != nil)
        .screenshotSafeHelp(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(send.isOpen ? .isSelected : [])
    }

    /// The width inside the window's padding.
    private var contentWidth: CGFloat {
        ScreenshotQuickPreviewController.size(showingLink: false, offersSend: offersSend).width - 30
    }

    /// Where the picture was, once it is on its way.
    private func sentNote(_ name: String) -> some View {
        Label(SessionPictureStrings.forLanguage(L10n.shared.language).sentTo(name), systemImage: "checkmark.circle.fill")
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .transition(.opacity)
    }

    private var editTitle: String {
        send.isOpen ? SessionPictureStrings.forLanguage(L10n.shared.language).drawOn : strings.editButton
    }

    private var thumbnailDismissButton: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(6)
        .screenshotSafeHelp("\(strings.done)  (⎋)")
        .accessibilityLabel(strings.done)
    }

    private var thumbnailButtons: some View {
        HStack(spacing: 5) {
            if featureRuntime.isAvailable(.screenOCR) {
                thumbnailButton(symbol: "text.viewfinder", title: strings.copyTextButton,
                                action: copyText)
            }
            thumbnailButton(symbol: "square.and.arrow.up", title: strings.shareButton,
                            action: systemShare)
                .background(ShelfSharePickerAnchor(anchor: shareAnchor))
            thumbnailButton(symbol: "pin", title: strings.pinButton) { perform(.pin) }
        }
        .padding(6)
    }

    private func thumbnailButton(symbol: String,
                                 title: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .screenshotSafeHelp(title)
        .accessibilityLabel(title)
    }

    private var preview: some View {
        VStack(spacing: 10) {
            Button {
                perform(.edit)
            } label: {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: contentWidth, maxHeight: 138)
                    .frame(width: embedded ? nil : contentWidth, height: 138)
                    .background(Color.black.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .onDrag(dragItem)
            .screenshotSafeHelp(editTitle)
            .accessibilityLabel(editTitle)
            // Sent, it leaves toward the island, at the top of the screen (#659).
            .scaleEffect(send.sent != nil && !reduceMotion ? 0.15 : 1, anchor: .top)
            .offset(y: send.sent != nil && !reduceMotion ? -60 : 0)
            .opacity(send.sent == nil ? 1 : 0)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .easeIn(duration: 0.4), value: send.sent?.id)
            .overlay {
                if let sent = send.sent {
                    sentNote(sent.name)
                }
            }
            .animation(.easeOut(duration: 0.2).delay(reduceMotion ? 0 : 0.25), value: send.sent?.id)
            .overlay(alignment: .topLeading) {
                if showsDismissButton { thumbnailDismissButton }
            }
            .overlay(alignment: .topTrailing) {
                // The floating action row already fills its fixed width in
                // longer languages, so Copy text, share and pin ride on the
                // thumbnail there instead of squeezing Save, Copy and Edit.
                if !embedded { thumbnailButtons }
            }

            if let record = model.sharedRecord {
                sharedLinkRow(record)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if !embedded { actionBar }

            // Under everything else, so that nothing moves as it opens.
            if send.isOpen {
                ScreenshotSendPanel(model: send, embedded: embedded, addAnother: addAnother)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sendHeightChanged($0) }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(10)
        .frame(width: embedded ? nil : contentWidth + 30)
        // The window may still be on its way to this height.
        .frame(maxHeight: embedded ? nil : .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: embedded ? 0 : 16, style: .continuous))
        .background {
            if !embedded {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.regularMaterial)
            }
        }
        .overlay {
            if !embedded {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            }
        }
        .onHover(perform: previewHoverChanged)
    }

    private func previewHoverChanged(_ inside: Bool) {
        // The island tracks the image and header together. Leaving just the
        // image must not restart dismissal while its actions are still hovered.
        guard !embedded else { return }
        hoverChanged(inside)
    }

    private func sharedLinkRow(_ record: ScreenshotShareRecord) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.url.absoluteString)
                    .font(.system(size: 11, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                HStack(spacing: 3) {
                    Text(strings.expiresLabel)
                    Text(record.expiresAt, style: .relative)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            Button(action: copySharedLink) {
                Image(systemName: "doc.on.doc")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(model.deletingShare)
            .screenshotSafeHelp(strings.copyLink)
            .accessibilityLabel(strings.copyLink)
            Button(role: .destructive, action: deleteSharedLink) {
                Group {
                    if model.deletingShare {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "trash")
                    }
                }
                .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(model.deletingShare)
            .screenshotSafeHelp(strings.deleteLink)
            .accessibilityLabel(strings.deleteLink)
        }
        .padding(.horizontal, 9)
        .frame(width: embedded ? nil : contentWidth, height: 48)
        .background(Color.primary.opacity(0.055),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        )
    }

    /// A code was found: open the result panel that spells out its content.
    private var qrControl: some View {
        Button(action: showQR) {
            Image(systemName: "qrcode")
                .frame(width: embedded ? 28 : 22, height: embedded ? 28 : 18)
        }
        .modifier(ScreenshotPreviewActionStyle(embedded: embedded, accent: .brandAccent))
        .controlSize(.small)
        .tint(.brandAccent)
        .screenshotSafeHelp(L10n.shared.s.qrResultTitle)
        .accessibilityLabel(L10n.shared.s.qrResultTitle)
    }

    /// Runs OCR against the full-resolution capture and copies its text.
    private var textControl: some View {
        Button(action: copyText) {
            Image(systemName: "text.viewfinder").frame(width: 28, height: 28)
        }
        .modifier(ScreenshotPreviewActionStyle(embedded: true))
        .controlSize(.small)
        .screenshotSafeHelp(strings.copyTextButton)
        .accessibilityLabel(strings.copyTextButton)
    }

    @ViewBuilder private var shareMenu: some View {
        if embedded {
            // The island hides the menu arrow, so a primary action would leave
            // the durations behind a press and hold that nothing hints at. A
            // click there opens the durations, as it always has.
            shareMenuChrome(Menu { shareDurations } label: { shareMenuLabel },
                            help: strings.shareSectionTitle)
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 28, height: 28)
        } else {
            shareMenuChrome(Menu { shareDurations } label: { shareMenuLabel } primaryAction: {
                share(.saved())
            }, help: "\(strings.shareSectionTitle) · \(ScreenshotShareDuration.saved().title(strings))")
                .menuStyle(.button).buttonStyle(.bordered).controlSize(.small)
        }
    }

    private var shareDurations: some View {
        ForEach(ScreenshotShareDuration.allCases) { duration in
            Button(duration.title(strings)) { share(duration) }
        }
    }

    private var shareMenuLabel: some View {
        Group {
            if model.sharing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "link")
            }
        }
        .frame(width: embedded ? 28 : 22, height: embedded ? 28 : 18)
    }

    private func shareMenuChrome(_ menu: some View, help: String) -> some View {
        menu
            .disabled(model.sharing)
            .screenshotSafeHelp(model.sharing ? strings.sharingHUD : help)
            .accessibilityLabel(strings.shareSectionTitle)
    }

    private func actionButton(symbol: String,
                              title: String,
                              shortcut: String,
                              disabled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if embedded { Image(systemName: symbol).frame(width: 28, height: 28) }
                else { Label(title, systemImage: symbol) }
            }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .modifier(ScreenshotPreviewActionStyle(embedded: embedded))
        .controlSize(.small)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .screenshotSafeHelp("\(title)  (\(shortcut))")
        .accessibilityLabel(title)
    }
}

/// The island header has its own surface; native button bezels waste the space
/// needed by its title at the minimum width. Keep 28-point targets in that host.
private struct ScreenshotPreviewActionStyle: ViewModifier {
    let embedded: Bool
    var prominent = false
    /// A label color of its own, as the found QR code's button has; others
    /// keep the system's label color (#488).
    var accent: Color? = nil

    @ViewBuilder func body(content: Content) -> some View {
        if embedded {
            content.buttonStyle(NotchButtonStyle(cornerRadius: 8))
                .background(prominent ? Color.white.opacity(0.14) : .clear,
                            in: RoundedRectangle(cornerRadius: 8))
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else if let accent {
            content.buttonStyle(.bordered).tint(accent)
        } else {
            content.buttonStyle(.brandBordered)
        }
    }
}
