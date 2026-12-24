// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import SwiftUI

/// Parts of the Agents pages laid out as Settings lays them out (#615): a row
/// wider than its page moves the whole page aside, under the sidebar, and a
/// mute that is over must not read as one that goes on.
enum AgentPagesLayoutTests {
    static func run(_ suite: TestSuite) {
        newRule(suite)
        muteLine(suite)
    }

    // MARK: The new rule

    /// What the new rule is about and what it does are two rows of segments,
    /// beside each other only in the languages where both fit. A row too long
    /// for the page by itself is a menu.
    private static func newRule(_ suite: TestSuite) {
        // The card's rows at the Settings window's minimum width: less the
        // sidebar at its widest, the page's margins, the card's own and the
        // space under the icon.
        let narrowest = CGFloat(SettingsWindowSupport.minContentWidth) - 240 - 22 * 2 - 16 * 2 - settingsRowTextInset
        for (language, _) in LocalizationTests.languages {
            for action in ApprovalRules.Action.allCases {
                let form = NewRule(language: language, action: action)
                let measured = NSHostingController(rootView: form)
                    .sizeThatFits(in: CGSize(width: narrowest, height: 2000)).width
                let choices = pickers(form, width: narrowest)
                let right = choices.map(\.maxX).max() ?? .infinity
                suite.expect(choices.count == 2 && measured <= narrowest + 0.5 && right <= narrowest + 0.5,
                             "\(language.rawValue): a new rule to \(action.rawValue) fits the narrowest Approvals page "
                             + "(\(Int(narrowest)) points): it measures \(Int(measured)), its choices end at \(Int(right))")
            }
            let roomy = pickers(NewRule(language: language, action: .allow), width: 1000)
            suite.expect(roomy.count == 2 && abs((roomy.first?.minY ?? 0) - (roomy.last?.minY ?? 1)) <= 0.5,
                         "\(language.rawValue): the new rule's choices share a line where both fit")
        }
    }

    /// Where the two choices are drawn, with the form at the page's left.
    private static func pickers(_ form: NewRule, width: CGFloat) -> [CGRect] {
        let host = NSHostingView(rootView: form.frame(width: width, alignment: .leading))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 600)
        host.layoutSubtreeIfNeeded()
        func found(in view: NSView) -> [CGRect] {
            view.subviews.flatMap { subview -> [CGRect] in
                guard subview is NSSegmentedControl || subview is NSPopUpButton else { return found(in: subview) }
                return [view.convert(subview.alignmentRect(forFrame: subview.frame), to: host)]
            }
        }
        return found(in: host)
    }

    // MARK: The mute

    /// A window that is not on the screen counts as seen, so the timeline runs.
    private final class Window: NSWindow {
        override var isVisible: Bool { true }
        override var occlusionState: NSWindow.OcclusionState { [.visible] }
    }

    private final class Drawn {
        var muted: Bool?
    }

    private static func muteLine(_ suite: TestSuite) {
        let now = Date().timeIntervalSince1970
        func check(_ until: Double, first: Bool?, last: Bool, _ message: String) {
            let drawn = Drawn()
            var seen: Bool?
            let window = Window(contentRect: CGRect(x: 0, y: 0, width: 40, height: 20),
                                styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: Sounds(until: until) { drawn.muted = $0 })
            window.contentView = host
            defer { window.contentView = nil }
            func run(_ seconds: Double, until done: () -> Bool) {
                let deadline = Date().addingTimeInterval(seconds)
                while !done() && Date() < deadline {
                    host.layoutSubtreeIfNeeded()
                    if seen == nil { seen = drawn.muted }
                    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                }
            }
            // What it says at first, what it comes to say, and that it stays.
            run(5) { seen != nil && drawn.muted == last }
            run(0.15) { false }
            suite.expect(drawn.muted == last && (first == nil || seen == first),
                         "\(message) (at first \(String(describing: seen)), then \(String(describing: drawn.muted)))")
        }
        check(0, first: false, last: false, "sounds that were never muted don't read as muted")
        check(now - 3600, first: false, last: false, "a mute that is over doesn't read as one")
        check(now + 3600, first: true, last: true, "a mute that goes on reads as one")
        check(Date().timeIntervalSince1970 + 0.6, first: nil, last: false, "the mute's line goes when the mute ends")
    }
}
