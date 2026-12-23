// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#if OPENBAR_DEVELOPMENT
import AppKit
import SwiftUI

/// `--finish-probe <folder>` draws the strip that finishes a session's work
/// (#618) on the handoff probe's made-up session into PNGs, offscreen, and
/// quits: each step, narrow, enlarged and on the session's page, in the
/// app's language. `--finish-story <folder>` goes from the first step to the
/// last on a sample checkout and draws every frame of it. Neither reads a
/// session nor a repository, or writes a preference.
enum NotchSessionFinishProbe {
    static func isRequested(by arguments: [String]) -> Bool {
        arguments.contains("--finish-probe") || arguments.contains("--finish-story")
    }

    static func runAndExit() {
        let arguments = CommandLine.arguments
        let story = arguments.contains("--finish-story")
        let folder = arguments.firstIndex { $0 == "--finish-probe" || $0 == "--finish-story" }
            .flatMap { arguments.dropFirst($0 + 1).first }
            .map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        MainActor.assumeIsolated { story ? tell(to: folder) : draw(to: folder) }
        print("finish probe: \(folder.path)")
        exit(0)
    }

    private static func check(_ name: String, _ state: SessionFinish.CheckState) -> SessionFinish.Check {
        SessionFinish.Check(name: name, state: state, job: 1)
    }

    private static func pr(_ tests: SessionFinish.CheckState, waiting: Bool = false) -> SessionFinish.PR {
        SessionFinish.PR(number: 128, url: "https://github.com/sample/ios-client/pull/128", draft: true,
                         checks: waiting ? [] : [check("Build", .passed), check("Lint", .passed), check("Tests", tests)], waiting: waiting)
    }

    static func status(_ step: SessionFinish.Step, pr: SessionFinish.PR? = nil, branch: String = "feat/dark-mode") -> SessionFinish.Status {
        var status = SessionFinish.Status(step: step, branch: branch, head: "a", ahead: 2, unpushed: 1, worktree: true, pr: pr)
        if step == .commit {
            status.files = [("Sources/Settings/SettingsView.swift", true), ("Sources/Theme/Colors.swift", true),
                            ("Sources/Home/HomeView.swift", true), ("Package.resolved", false)]
                .map { SessionFinish.File(path: $0.0, touched: $0.1) }
            status.fileCount = 4
            status.leftOut = 1
        }
        return status
    }

    private static let log = """
        Run swift test
        Test Suite 'ThemeTests' started
        ThemeTests.swift:48: error: testDarkBackground : XCTAssertEqual failed: ("#101012") is not equal to ("#000000")
        Executed 48 tests, with 1 failure
        Process completed with exit code 1.
        """

    @MainActor private static func session() -> ClaudeSession {
        var session = NotchSessionHandoffProbe.session(previews: true, clean: true)
        session.title = "Dark mode"
        return session
    }

    @MainActor private static func window<V: View>(_ view: V, _ size: CGSize) -> (NSWindow, NSHostingView<AnyView>) {
        let host = NSHostingView(rootView: AnyView(view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .padding(14)
            .background(Color.black)
            .environment(\.colorScheme, .dark)))
        host.frame = CGRect(x: 0, y: 0, width: size.width + 28, height: size.height + 28)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: 40, y: 40))
        window.orderFrontRegardless()
        return (window, host)
    }

    @MainActor private static func shoot(_ host: NSView, _ file: URL) {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }

    @MainActor private static func draw(to folder: URL) {
        let session = session()
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        typealias Model = NotchSessionFinishModel
        func model(_ status: SessionFinish.Status?, _ pose: (Model) -> Void) -> Model {
            let model = Model(session: session)
            model.still = true
            model.pose(status)
            pose(model)
            return model
        }
        func strip(_ name: String, _ status: SessionFinish.Status?, width: CGFloat = 512, height: CGFloat = 170, pose: (Model) -> Void = { _ in }) {
            NotchSessionFinishStrip.probe = model(status, pose)
            let (window, host) = window(NotchSessionFinishStrip(session: session, text: text, gap: 0) {}, CGSize(width: width, height: height))
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            shoot(host, folder.appendingPathComponent(name + ".png"))
            window.orderOut(nil)
        }
        let commit = status(.commit), failed = status(.open, pr: pr(.failed))
        let long = status(.commit, branch: "feat/a-very-long-branch-name-that-says-everything-about-the-dark-mode-work")
        strip("ready", commit)
        strip("commit", commit, height: 220) { $0.pose(commit, panel: .form) }
        strip("commit-files", commit, height: 300) { $0.pose(commit, panel: .form, listing: true) }
        strip("open-pr", status(.openPR))
        strip("push", status(.push, pr: pr(.passed)))
        strip("checks", status(.open, pr: pr(.running)))
        strip("waiting", status(.open, pr: pr(.running, waiting: true)))
        strip("passed", status(.open, pr: pr(.passed)))
        strip("failed", failed)
        strip("log", failed, height: 270) { $0.pose(failed, panel: .log, log: log) }
        strip("fix", failed, height: 270) { $0.pose(failed, panel: .fix, log: log) }
        strip("merged", status(.merged, pr: pr(.passed)))
        strip("unsaved", status(.merged, pr: pr(.passed))) { $0.pose(status(.merged, pr: pr(.passed)), panel: .unsaved) }
        strip("all-done", nil) { $0.pose(nil, goodbye: .allDone) }
        strip("error", status(.openPR), height: 200) { $0.pose(status(.openPR), problem: .rejected) }
        strip("hook", commit, height: 260) { $0.pose(commit, panel: .form, problem: .hook(message: "lint: 2 errors", output: "")) }
        strip("narrow", long, width: 300, height: 210)
        strip("narrow-failed", failed, width: 300, height: 220)
        for (name, size) in [("page", CGSize(width: 540, height: 600)), ("page-large", CGSize(width: 1180, height: 680))] {
            NotchSessionFinishStrip.probe = model(failed) { _ in }
            let defaults = UserDefaults(suiteName: "com.openbar.tests.finish-probe")!
            defaults.register(defaults: Defaults.registeredDefaults.merging([DefaultsKey.notchSessionsContentPreview: true]) { $1 })
            let page = name == "page" ? AnyView(NotchClaudeSessionDetailView(session: session, size: size))
                : AnyView(NotchClaudeSessionLargeView(session: session, text: text, open: {}, showDiff: {}, showChanges: {}))
            let (window, host) = window(page.defaultAppStorage(defaults), size)
            RunLoop.main.run(until: Date().addingTimeInterval(1.4))
            shoot(host, folder.appendingPathComponent(name + ".png"))
            window.orderOut(nil)
        }
        NotchSessionFinishStrip.probe = nil
    }

    // MARK: The story

    @MainActor private static var now: SessionFinish.Status?

    /// A sample checkout which goes from changes to a merged pull request as
    /// the buttons are pressed.
    @MainActor private static func tell(to folder: URL) {
        let session = session()
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        let wait = { (ms: Int) async in _ = try? await Task.sleep(for: .milliseconds(ms)) }
        now = status(.commit)
        SessionFinishCalls.shared.status = { _, _, _ in now }
        SessionFinishCalls.shared.commit = { _, _, _, _, _ in
            await wait(500)
            now = status(.openPR)
            return .success("b")
        }
        SessionFinishCalls.shared.openPR = { _, _, _ in
            await wait(900)
            now = status(.open, pr: pr(.running))
            return .success(.pr(pr(.running)))
        }
        SessionFinishCalls.shared.cleanUp = { _, _, _ in
            await wait(700)
            now = nil
            return nil
        }
        let model = NotchSessionFinishModel(session: session)
        NotchSessionFinishStrip.probe = model
        let (_, host) = window(NotchSessionFinishStrip(session: session, text: text, gap: 0) {}, CGSize(width: 512, height: 190))
        let start = Date()
        var steps: [(Double, @MainActor () -> Void)] = [
            (1.2, { model.open(.form) }),
            (2.6, { model.commit(session, "Dark mode", withPR: true) }),
            (6.4, { now = status(.open, pr: pr(.passed)); Task { await model.look(session, "", .here) } }),
            (8.4, { now = status(.merged, pr: pr(.passed)); Task { await model.look(session, "", .here) } }),
            (10.0, { model.cleanUp(session, "Dark mode", anyway: false) }),
        ]
        var frame = 0
        while Date().timeIntervalSince(start) < 14 {
            let time = Date().timeIntervalSince(start)
            if let step = steps.first, time >= step.0 {
                steps.removeFirst()
                step.1()
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            // Named by its time, as drawing a frame takes a while of its own.
            shoot(host, folder.appendingPathComponent(String(format: "%05d-%06d.png", frame, Int(time * 1000))))
            frame += 1
        }
    }
}
#endif
