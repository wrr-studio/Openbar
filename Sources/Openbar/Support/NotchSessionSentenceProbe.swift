// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#if OPENBAR_DEVELOPMENT
import AppKit
import SwiftUI

/// `--sentence-probe <folder>` draws one sentence for each finished turn
/// (#658) on made-up sessions into PNGs, offscreen, and quits: the list's
/// rows, a session's page and the enlarged one, the notice beside a camera,
/// in a capsule and on a side edge, and the closed strip, in the app's
/// language (`-appLanguage de` picks one for a run). It reads no session and
/// writes no preference: the views get a scratch suite that is only
/// registered, never saved.
enum NotchSessionSentenceProbe {
    static func isRequested(by arguments: [String]) -> Bool { arguments.contains("--sentence-probe") }

    static func runAndExit() {
        let arguments = CommandLine.arguments
        let folder = arguments.firstIndex(of: "--sentence-probe")
            .flatMap { arguments.dropFirst($0 + 1).first }
            .map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        var failures: [String] = []
        MainActor.assumeIsolated { draw(to: folder, failures: &failures) }
        if failures.isEmpty {
            print("sentence probe: ok, \(folder.path)")
            exit(0)
        }
        failures.forEach { print("sentence probe: \($0)") }
        exit(1)
    }

    private static let now = Date()

    private static func session(_ name: String, _ reply: String, recap: String? = nil, clean: Bool = true,
                                phase: ClaudeSessionPhase = .finished) -> ClaudeSession {
        var session = NotchSessionHandoffProbe.session(previews: true, clean: clean, phase: phase)
        session.lastText = reply
        session.recap = recap
        session.turnDone = true
        session.tasks = nil
        session.title = nil
        session.chat = session.chat.map { message in
            message.endsTurn ? ClaudeChatMessage(id: message.id, role: .assistant, text: reply, at: message.at, endsTurn: true) : message
        }
        let shown = SessionSentence.decorate([session], mode: .found, now: now)[0]
        return shown
    }

    @MainActor private static func draw(to folder: URL, failures: inout [String]) {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        let defaults = UserDefaults(suiteName: "com.openbar.tests.sentence-probe")!
        defaults.register(defaults: Defaults.registeredDefaults.merging([
            DefaultsKey.notchSessionsContentPreview: true, DefaultsKey.notchSideNotices: NotchSideNoticeStyle.card.rawValue,
        ]) { $1 })
        func save<V: View>(_ name: String, _ view: V, size: CGSize) {
            let root = view
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .padding(14)
                .background(Color.black)
                .environment(\.colorScheme, .dark)
                .defaultAppStorage(defaults)
            let host = NSHostingView(rootView: root)
            host.frame = CGRect(x: 0, y: 0, width: size.width + 28, height: size.height + 28)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                failures.append("no image for \(name)")
                return
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            window.orderOut(nil)
            guard let data = rep.representation(using: .png, properties: [:]),
                  (try? data.write(to: folder.appendingPathComponent(name + ".png"))) != nil else {
                failures.append("could not write \(name)")
                return
            }
        }

        let body = "The middleware read the old cookie name, so every signed-in request was sent back to the login page. "
            + "I renamed it in one place and added a test for both names."
        let asking = session("web", body + "\n\nTL;DR: Fixed the login redirect and the tests pass. Should the old links redirect too?",
                             clean: false)
        let told = session("api", body, recap: "Moving the API to the new client: 12 of 14 endpoints are done and the tests pass. "
            + "Next: the two upload endpoints.")
        let worked = session("site", "The retry now backs off after each failure. " + body)
        let short = session("docs", "Fixed the typo in the install guide.", phase: .idle)
        let long = session("app", body + "\n\nTL;DR?: The export now writes each file once and the tests pass on every platform. "
            + "Which of the two old export folders should I delete before I go on with the migration?")

        let rows = VStack(spacing: 6) {
            ForEach(Array([asking, long, told, worked, short].enumerated()), id: \.offset) { index, session in
                NotchClaudeSessionRow(session: session, name: ["web", "app", "api", "site", "docs"][index], now: now, text: text, open: {})
            }
        }
        save("rows", rows, size: CGSize(width: 560, height: 256))
        save("rows-narrow", rows, size: CGSize(width: 400, height: 256))

        let page = CGSize(width: 540, height: 470)
        save("page-question", NotchClaudeSessionDetailView(session: asking, size: page), size: page)
        save("page-recap", NotchClaudeSessionDetailView(session: told, size: page), size: page)
        save("page-short", NotchClaudeSessionDetailView(session: short, size: page), size: page)
        save("page-large", NotchClaudeSessionLargeView(session: asking, text: text, open: {}, showDiff: {}),
             size: CGSize(width: 1180, height: 620))

        let camera = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32, cameraWidth: 180,
                                   layout: .spacious)
        var capsule = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1920, height: 1080), safeAreaTop: 0, cameraWidth: 0,
                                    silhouette: .capsule)
        capsule.compactSideRoom = 500
        let side = NotchGeometry.side(.right, screen: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                      visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055), scale: 2, offset: 0.5)
        for (name, session) in [("question", asking), ("long", long), ("recap", told), ("short", short)] {
            var finished = session
            finished.phase = .finished
            finished = SessionSentence.decorate([finished], mode: .found, now: now)[0]
            let words = NotchClaudeSessionsSupport.finishedNotice(text.finishedAfter("4m"), session: finished, text: text)
            let notice = NotchNotice(event: .sessions, title: "openbar", detail: words.detail,
                                     symbol: NotchClaudeSessionsSupport.symbol(finished.asksYou ? .waitingInput : .finished),
                                     agent: .claude, sessionID: finished.id, accent: words.accent,
                                     sentence: NotchClaudeSessionsSupport.sentenceWords(finished, facts: true, text: text))
            let beside = notice.size(in: camera)
            let shift = camera.noticeShift(notice.wings(in: camera))
            save("notice-\(name)", ZStack(alignment: .top) {
                NotchShape.island(height: beside.height, geometry: camera).fill(Color(white: 0.09))
                NotchNoticeView(notice: notice, geometry: camera).offset(x: -shift)
                RoundedRectangle(cornerRadius: 9).fill(Color.black)
                    .frame(width: camera.noticeCameraGap - 8, height: camera.stripHeight - 2).offset(x: -shift)
            }.frame(width: beside.width, height: beside.height, alignment: .top), size: beside)
            let row = NotchCapsuleLayout.surface(
                content: NotchCapsuleLayout.noticeContent(title: notice.title, detail: notice.detail, level: false),
                maximum: NotchCapsuleLayout.Maximum.notice, geometry: capsule)
            let floating = notice.sentence.map { NotchCapsuleLayout.noticeSurface(row: row, sentence: $0, geometry: capsule) } ?? row
            save("capsule-\(name)", ZStack(alignment: .top) {
                NotchShape.island(height: floating.height, geometry: capsule).fill(Color(white: 0.09))
                NotchCapsuleNoticeView(notice: notice, geometry: capsule, size: floating)
            }.frame(width: floating.width, height: floating.height, alignment: .top), size: floating)
            let card = NotchSideNoticeCard.layout(notice, geometry: side, style: .card).size
            save("side-\(name)", NotchSideNoticeCard(notice: notice, geometry: side)
                    .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 18)), size: card)
        }

        var counts = ClaudeSessionCounts(working: 1, finished: 2, asking: 1)
        counts.open = 3
        let resting = ClaudeSessionCounts(finished: 1, asking: 2)
        save("strip", HStack(spacing: 30) {
            NotchClaudeSessionStripMark(counts: counts, size: 14)
            NotchClaudeSessionStripCounts(counts: counts, size: 13)
            NotchClaudeSessionStripMark(counts: resting, size: 14)
            NotchClaudeSessionStripCounts(counts: resting, size: 13)
        }, size: CGSize(width: 330, height: 24))
    }
}
#endif
