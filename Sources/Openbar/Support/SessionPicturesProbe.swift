// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

#if OPENBAR_DEVELOPMENT
import AppKit
import SwiftUI

/// `--pictures-probe <folder>` draws what a session and the person show each
/// other (#659) on made-up sessions into PNGs and quits: the agent's pictures
/// on the page and opened large, the notice, New session, and the screenshot's
/// preview as its list of sessions opens. `--pictures-story <folder>` presses
/// the real buttons one after another and draws every frame. The pictures are
/// files of its own; it reads no session and sends nothing.
enum SessionPicturesProbe {
    /// The sessions the preview lists, in place of the running ones.
    static var sessions: [ClaudeSession]?

    static func isRequested(by arguments: [String]) -> Bool {
        arguments.contains("--pictures-probe") || arguments.contains("--pictures-story")
    }

    static func runAndExit() {
        let arguments = CommandLine.arguments
        let story = arguments.contains("--pictures-story")
        let folder = arguments.firstIndex { $0 == "--pictures-probe" || $0 == "--pictures-story" }
            .flatMap { arguments.dropFirst($0 + 1).first }
            .map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        // Its own preferences: the running build's stay as they are.
        UserDefaults.standard.register(defaults: Defaults.registeredDefaults.merging([
            DefaultsKey.notchSessionsContentPreview: true, DefaultsKey.notchEnabled: true,
            DefaultsKey.notchSessionsEnabled: true]) { $1 })
        UserDefaults.standard.register(defaults: AppFeature.availabilityDefaults)
        // SwiftUI makes the elements the buttons are pressed through only for one that asks.
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        let missing = MainActor.assumeIsolated { story ? tell(to: folder) : draw(to: folder) }
        missing.forEach { print("pictures probe: missing \($0)") }
        print("pictures probe: \(folder.path)")
        exit(missing.isEmpty ? 0 : 1)
    }

    // MARK: Made up

    /// A shop's cart, before and after its button got its room back.
    @MainActor private static func cart(after: Bool) -> NSImage {
        let view = VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Fern & Co").font(.system(size: 20, weight: .bold, design: .serif))
                Spacer()
                Text("Cart (2)").font(.system(size: 13))
            }
            ForEach(["Monstera, large", "Clay pot, 24 cm"], id: \.self) { name in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.78, green: 0.87, blue: 0.78)).frame(width: 44, height: 44)
                    Text(name).font(.system(size: 14))
                    Spacer()
                    Text(name.hasPrefix("M") ? "$48" : "$21").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                }
            }
            Divider()
            HStack {
                Text("Total  $69").font(.system(size: 16, weight: .semibold))
                Spacer()
                Text("Check out").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, after ? 22 : 4).padding(.vertical, after ? 11 : 2)
                    .background(Color(red: 0.13, green: 0.4, blue: 0.27), in: RoundedRectangle(cornerRadius: after ? 9 : 2))
            }
        }
        .padding(26).frame(width: 520, height: 300).background(.white).foregroundStyle(.black).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.nsImage ?? NSImage()
    }

    private static func png(_ image: NSImage) -> Data? {
        image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
    }

    private static func session(_ id: String, _ project: String, _ phase: ClaudeSessionPhase, ago: TimeInterval,
                                provider: ClaudeSessionProvider = .claude, host: ClaudeSessionHost = .terminal(tty: "/dev/ttys001"),
                                cwd: String? = nil) -> ClaudeSession {
        let now = Date()
        var session = ClaudeSession(id: "pictures-probe-\(id)", pid: 0, cwd: cwd ?? "/sample/\(project)", project: project, name: id,
                                    model: "claude-opus-5-6", host: host, phase: phase, phaseSince: now.addingTimeInterval(-ago),
                                    turnStarted: now.addingTimeInterval(-ago - 200), timeline: [], subagents: [],
                                    tokens: AgentTokens(input: 4000, output: 18000), cost: 0.84, title: id, hooked: true)
        session.provider = provider
        session.lastActive = now.addingTimeInterval(-ago)
        return session
    }

    /// The turn's own: real files in a folder of the probe, named in its reply.
    @MainActor private static func pictured(in folder: URL) -> ClaudeSession {
        let files = folder.appendingPathComponent("files", isDirectory: true)
        try? FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        try? png(cart(after: false))?.write(to: files.appendingPathComponent("cart-before.png"))
        try? png(cart(after: true))?.write(to: files.appendingPathComponent("cart-after.png"))
        var session = session("checkout-fix", "fern-shop", .finished, ago: 20, cwd: files.path)
        let reply = "The button has its padding back. Here is the cart, cart-before.png and cart-after.png."
        session.lastText = reply
        session.turnEndedAt = Date().addingTimeInterval(-20)
        session.turnCompleted = true
        session.chat = [ClaudeChatMessage(id: 1, role: .user, text: "Fix the button in the cart.", at: Date().addingTimeInterval(-220)),
                        ClaudeChatMessage(id: 2, role: .assistant, text: reply, at: Date().addingTimeInterval(-20), endsTurn: true)]
        return session
    }

    private static let others = [
        session("Rate limits", "api", .generating, ago: 60, provider: .codex),
        session("Release notes", "docs", .waitingPermission, ago: 240),
        session("Nightly import", "warehouse", .finished, ago: 900, host: .remote(alias: "build-box", tmux: true)),
    ]

    // MARK: Drawing

    @MainActor private static func window<V: View>(_ view: V, _ size: CGSize) -> (NSWindow, NSView) {
        let host = NSHostingView(rootView: AnyView(view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .padding(14).background(Color.black).environment(\.colorScheme, .dark)))
        host.frame = CGRect(x: 0, y: 0, width: size.width + 28, height: size.height + 28)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: 40, y: 40))
        window.orderFrontRegardless()
        return (window, host)
    }

    private static func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    @MainActor private static func shoot(_ view: NSView, _ file: URL) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }

    /// The window as the screen shows it, with its material and shadow.
    @MainActor private static func photograph(_ window: NSWindow, _ file: URL) {
        let camera = Process()
        camera.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        camera.arguments = ["-x", "-l\(window.windowNumber)", file.path]
        try? camera.run()
        while camera.isRunning { wait(0.05) }
    }

    /// Presses the button a screen reader would find by that name.
    @MainActor private static func press(_ name: String, in view: NSView) -> Bool {
        var look: [AnyObject] = [view]
        while !look.isEmpty {
            let element = look.removeFirst()
            if element.accessibilityRole?() == .button, element.accessibilityLabel?() == name {
                return element.accessibilityPerformPress?() ?? false
            }
            look += (element.accessibilityChildren?() ?? []) as [AnyObject]
        }
        return false
    }

    @MainActor private static func preview(_ image: NSImage, picked: String?) -> (ScreenshotQuickPreviewController, ScreenshotSendModel)? {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let screen = NSScreen.main else { return nil }
        let area = CGRect(x: screen.visibleFrame.midX - 260, y: screen.visibleFrame.midY + 40, width: 520, height: 300)
        let capture = ScreenshotSelectionController.Capture(image: picture, scale: 2, anchorRect: area)
        let send = ScreenshotSendModel(capture: capture, likely: Task { ScreenshotSendModel.Likely(captured: [picked].compactMap { $0 }) })
        let controller = ScreenshotQuickPreviewController(
            capture: capture, strings: FeatureStrings.screenshot(L10n.shared.language), defaultAction: .none, completedActions: [],
            dismissInterval: nil, send: send, addAnother: {}, draw: {}, action: { [$0] }, share: { _, done in done(nil) },
            shareFile: { nil }, onClose: {})
        return (controller, send)
    }

    @MainActor private static func draw(to folder: URL) -> [String] {
        let text = SessionPictureStrings.forLanguage(L10n.shared.language)
        let session = pictured(in: folder)
        var missing: [String] = []
        for (name, size) in [("page", CGSize(width: 540, height: 420)), ("page-large", CGSize(width: 1080, height: 620))] {
            let model = NotchSessionPicturesModel()
            let page: AnyView = name == "page" ? AnyView(NotchClaudeSessionDetailView(session: session, size: size))
                : AnyView(NotchClaudeSessionLargeView(session: session, text: FeatureStrings.notchClaudeSessions(L10n.shared.language),
                                                      open: {}, pictures: model)
                    .sessionPictures(model, of: session, previews: true, large: true))
            let (window, host) = window(page, size)
            wait(1.6)
            shoot(host, folder.appendingPathComponent(name + ".png"))
            if press(text.show("cart-after.png"), in: host) {
                wait(0.8)
                shoot(host, folder.appendingPathComponent(name + "-picture.png"))
                if press(text.compare, in: host) {
                    wait(0.5)
                    shoot(host, folder.appendingPathComponent(name + "-compare.png"))
                } else { missing.append(name + ": compare") }
            } else { missing.append(name + ": the thumbnail") }
            window.orderOut(nil)
        }

        let geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32,
                                     cameraWidth: 180, layout: .spacious)
        let sessionText = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        let notice = NotchNotice(event: .sessions, title: "checkout-fix", detail: sessionText.finishedAfter("4m"),
                                 symbol: NotchClaudeSessionsSupport.symbol(.finished), agent: .claude, sessionID: session.id,
                                 picture: SessionPictures.noticePicture(session))
        if notice.picture == nil { missing.append("the notice's picture") }
        let wings = notice.wings(in: geometry)
        let width = wings.leading + geometry.noticeCameraGap + wings.trailing
        let (strip, stripHost) = window(NotchNoticeView(notice: notice, geometry: geometry), CGSize(width: width, height: geometry.stripHeight))
        wait(0.4)
        shoot(stripHost, folder.appendingPathComponent("notice.png"))
        strip.orderOut(nil)

        for dark in [true, false] {
            sessions = [session] + others
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            guard let (controller, send) = preview(cart(after: false), picked: session.id) else { return missing + ["a display"] }
            controller.show(inNotch: false)
            wait(0.8)
            guard let window = NSApp.windows.first(where: { controller.protectedWindowIDs.contains(CGWindowID($0.windowNumber)) }),
                  let content = window.contentView else { return missing + ["the preview's window"] }
            let suffix = dark ? "" : "-light"
            photograph(window, folder.appendingPathComponent("preview\(suffix).png"))
            if press(text.sendToSession, in: content) {
                wait(0.8)
                send.words = "The button lost its padding"
                wait(0.4)
                photograph(window, folder.appendingPathComponent("preview-send\(suffix).png"))
            } else { missing.append("Send to session") }
            controller.close()
        }
        NSApp.appearance = nil
        return missing
    }

    // MARK: The story

    @MainActor private static func tell(to folder: URL) -> [String] {
        let text = SessionPictureStrings.forLanguage(L10n.shared.language)
        let session = pictured(in: folder)
        var missing: [String] = []
        let size = CGSize(width: 640, height: 440)
        let (_, host) = window(NotchClaudeSessionDetailView(session: session, size: size), size)
        var steps: [(Double, String)] = [(2.0, text.show("cart-after.png")), (3.6, text.previous), (5.0, text.compare),
                                         (6.6, text.compare),
                                         (7.6, FeatureStrings.notchClaudeSessions(L10n.shared.language).handoffBack)]
        let start = Date()
        var frame = 0
        while Date().timeIntervalSince(start) < 9 {
            let time = Date().timeIntervalSince(start)
            if let step = steps.first, time >= step.0 {
                steps.removeFirst()
                if !press(step.1, in: host) { missing.append(step.1) }
            }
            wait(0.02)
            // Named by its time, as drawing a frame takes a while of its own.
            shoot(host, folder.appendingPathComponent(String(format: "%05d-%06d.png", frame, Int(time * 1000))))
            frame += 1
        }
        return missing
    }
}
#endif
