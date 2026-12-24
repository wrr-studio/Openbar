// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

#if OPENBAR_DEVELOPMENT
import AppKit
import SwiftUI

/// `--grok-probe <folder>` draws what the island and Settings show of Grok
/// (#602) on made-up readings into PNGs, offscreen, and quits: the AI page's
/// cards with a plan, pay as you go and credit, with a problem and with an
/// API team alone, the session rows, and the Settings section. It asks
/// nothing of Grok or xAI, reads no key and writes no preference. Another
/// language comes from the arguments, as `-appLanguage ru`.
enum NotchGrokProbe {
    static func isRequested(by arguments: [String]) -> Bool { arguments.contains("--grok-probe") }

    static func runAndExit() {
        let arguments = CommandLine.arguments
        let folder = arguments.firstIndex(of: "--grok-probe")
            .flatMap { arguments.dropFirst($0 + 1).first }
            .map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        var failures: [String] = []
        MainActor.assumeIsolated { draw(to: folder, failures: &failures) }
        failures.forEach { print("grok probe: \($0)") }
        if failures.isEmpty { print("grok probe: ok, \(folder.path)") }
        exit(failures.isEmpty ? 0 : 1)
    }

    static let now = Date()
    private static let day: TimeInterval = 86_400

    private static func snapshot(windows: [AgentLimitWindow], balances: [AgentBalance]) -> AgentUsageSnapshot {
        var records: [AgentUsageRecord] = []
        for back in 0..<14 {
            for provider in [AgentProvider.claude, .grok] {
                let scale = Double((back * 7) % 11 + 3) * (provider == .claude ? 1 : 0.7)
                records.append(AgentUsageRecord(
                    provider: provider, date: now.addingTimeInterval(-Double(back) * day - 600),
                    model: provider == .claude ? "claude-opus-5-5" : "grok-4.6", project: "shop",
                    session: "\(provider.rawValue)-\(back)",
                    tokens: AgentTokens(input: Int(9_000 * scale), cacheWrite: 0, cacheRead: Int(190_000 * scale), output: Int(6_000 * scale)),
                    cost: 0.4 * scale, savings: 0.2 * scale))
            }
        }
        let live = [AgentLiveSession(id: "grok:1", provider: .grok, started: now.addingTimeInterval(-94), lastActivity: now,
                                     model: "grok-4.6", project: "shop", tokens: AgentTokens(), cost: 0)]
        var limits: [AgentProvider: AgentLimits] = [.claude: AgentLimits(provider: .claude, windows: [
            AgentLimitWindow(id: "five_hour", kind: .session, minutes: 300, scope: nil, usedPercent: 34, resetsAt: now.addingTimeInterval(2.1 * 3600)),
            AgentLimitWindow(id: "seven_day", kind: .weekly, minutes: 10_080, scope: nil, usedPercent: 57, resetsAt: now.addingTimeInterval(3.4 * day)),
        ], observedAt: now.addingTimeInterval(-30), source: .account)]
        if !windows.isEmpty {
            limits[.grok] = AgentLimits(provider: .grok, windows: windows, observedAt: now.addingTimeInterval(-40), source: .account)
        }
        var snapshot = AgentUsageSummary.snapshot(records: records, limits: limits, live: live,
                                                  plans: [.grok: AgentPlan(name: "SuperGrok", monthlyPrice: nil)],
                                                  providers: [.claude, .grok], now: now)
        snapshot.balances = balances
        return snapshot
    }

    private static let week = AgentLimitWindow(id: "grok.weekly", kind: .weekly, minutes: 10_080, scope: nil, usedPercent: 61,
                                               resetsAt: now.addingTimeInterval(4.2 * day))
    private static let month = AgentLimitWindow(id: "grok.monthly", kind: .other, minutes: 43_200, scope: nil, usedPercent: 38,
                                                resetsAt: now.addingTimeInterval(12.4 * day))
    private static func money(_ id: String, _ used: Double, of limit: Double, estimated: Bool = false) -> AgentLimitWindow {
        var window = AgentLimitWindow.spending(id: id, used: used, limit: limit,
                                               resetsAt: estimated ? nil : now.addingTimeInterval(4.2 * day))!
        if estimated { window.estimatedResetsAt = now.addingTimeInterval(9 * day) }
        return window
    }

    private static func session(_ id: String, _ phase: ClaudeSessionPhase, title: String, failed: Bool = false) -> ClaudeSession {
        var session = ClaudeSession(
            id: "grok:\(id)", pid: 0, cwd: "/Users/me/code/shop", project: "shop", name: "shop", branch: "fix/cart", model: "grok-4.6",
            host: .terminal(tty: "/dev/ttys001"), phase: phase, phaseSince: now.addingTimeInterval(-90),
            turnStarted: now.addingTimeInterval(-240), timeline: [], subagents: [],
            tokens: AgentTokens(input: 21_000, output: 8_400), cost: 0.42, title: title, hooked: true, provider: .grok)
        if !phase.isActive { session.turnEndedAt = now.addingTimeInterval(-90) }
        if failed { session.failedAt = now.addingTimeInterval(-90) }
        session.turnCompleted = phase == .finished
        if phase == .limited {
            session.limitStop = ClaudeLimitStop(at: now.addingTimeInterval(-90), resetsAt: now.addingTimeInterval(2.3 * 3600), kind: nil)
        }
        return session
    }

    @MainActor private static func draw(to folder: URL, failures: inout [String]) {
        func save<V: View>(_ name: String, _ view: V, width: CGFloat, dark: Bool = true, background: Color = .black) {
            let root = view
                .frame(width: width, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .background(background)
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.locale, L10n.shared.language.formattingLocale())
            let host = NSHostingView(rootView: root)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = host.appearance
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            host.layoutSubtreeIfNeeded()
            // Twice the size, whatever the display it is drawn on.
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * 2), pixelsHigh: Int(host.bounds.height * 2),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
                return failures.append("no image for \(name)")
            }
            rep.size = host.bounds.size
            host.cacheDisplay(in: host.bounds, to: rep)
            window.orderOut(nil)
            guard let data = rep.representation(using: .png, properties: [:]),
                  (try? data.write(to: folder.appendingPathComponent(name + ".png"))) != nil else {
                return failures.append("could not write \(name)")
            }
        }
        cards(save: { save($0, $1, width: $2) })
        sessions(save: { save($0, $1, width: 520) })
        settings { name, view, dark in
            save(name, view, width: 460, dark: dark, background: dark ? Color(white: 0.13) : Color(white: 0.96))
        }
    }

    @MainActor private static func cards(save: (String, AnyView, CGFloat) -> Void) {
        let text = FeatureStrings.notchAgents(L10n.shared.language)
        let plan = AgentBalance(id: AgentBalance.plan, provider: .grok, amount: 12.34, estimated: false)
        let team = AgentBalance(id: AgentBalance.team, provider: .grok, amount: 32.84, estimated: true)
        func page(_ snapshot: AgentUsageSnapshot, display: NotchAgentLimitDisplay = .remaining, problem: String? = nil) -> AnyView {
            let providers = [AgentProvider.claude, .grok]
            let spend = NotchAgentTile(card: .spend, provider: nil, balances: snapshot.balances.count)
            return AnyView(VStack(spacing: NotchAgentSupport.spacing) {
                // Two to a row, as the page has them.
                HStack(spacing: NotchAgentSupport.spacing) {
                    NotchAgentLimitsCard(provider: .claude, snapshot: snapshot, now: now, display: display, text: text)
                    NotchAgentLimitsCard(provider: .grok, snapshot: snapshot, now: now, display: display, text: text, problem: problem)
                }
                .frame(height: NotchAgentSupport.limitsCardHeight)
                HStack(spacing: NotchAgentSupport.spacing) {
                    NotchAgentSpendCard(snapshot: snapshot, providers: providers, period: .week, text: text)
                    NotchAgentLiveCard(snapshot: snapshot, providers: providers, text: text)
                }
                .frame(height: NotchAgentSupport.height(of: spend))
            })
        }
        let usual = page(snapshot(windows: [week, money(AgentGrokServer.payAsYouGo, 3.55, of: 50)], balances: [plan]))
        save("cards-plan", usual, 520)
        // The narrowest page that still puts two in a row.
        save("cards-plan-narrow", usual, NotchAgentSupport.pairWidth)
        save("cards-plan-and-team", page(snapshot(windows: [month, money(AgentGrokServer.payAsYouGo, 3.55, of: 50),
                                                            money(AgentXAITeam.spending, 142.1, of: 200, estimated: true)],
                                                  balances: [plan, team]), display: .used), 520)
        save("cards-team-alone", page(snapshot(windows: [money(AgentXAITeam.spending, 42.1, of: 200, estimated: true)], balances: [team])), 520)
        save("cards-signed-out", page(snapshot(windows: [], balances: []),
                                      problem: NotchAgentSupport.grokFailure(.needsSignIn, language: L10n.shared.language)), 520)
    }

    @MainActor private static func sessions(save: (String, AnyView) -> Void) {
        let text = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        save("session-rows", AnyView(VStack(spacing: 8) {
            NotchClaudeSessionRow(session: session("1", .generating, title: "Fix the cart totals"), name: "shop", now: now, text: text, open: {})
            NotchClaudeSessionRow(session: session("2", .limited, title: "Move checkout to the new API"), name: "shop", now: now, text: text, open: {})
            NotchClaudeSessionRow(session: session("3", .idle, title: "Update the docs", failed: true), name: "site", now: now, text: text, open: {})
            NotchClaudeSessionRow(session: session("4", .finished, title: "Add a test for refunds"), name: "api", now: now, text: text, open: {})
        }))
        // Its to-do list, how hard it thinks and its no-ask mode.
        var working = session("5", .generating, title: "Round the totals per line")
        working.effort = "xhigh"
        working.autoMode = true
        working.tasks = ClaudeTaskProgress(done: 2, total: 5, current: "Run the tests")
        save("session-row-tasks", AnyView(NotchClaudeSessionRow(session: working, name: "shop", now: now, text: text, open: {})))
        // A question it asks, answered here.
        var asking = session("6", .waitingPermission, title: "Fix the cart totals")
        asking.permission = AgentGrok.question(call: "q1", input: ["questions": [
            ["question": "How should the totals be rounded?",
             "options": [["label": "Per line", "description": "Each line is rounded, then added up."],
                         ["label": "Per cart", "description": "Only the sum is rounded."]]],
            ["question": "Which tests should I add?", "multiSelect": true,
             "options": [["label": "Unit"], ["label": "End to end"]]],
        ]], at: now)
        save("question-card", AnyView(NotchClaudeSessionPermissionCard(session: asking, text: text, open: {})))
    }

    @MainActor private static func settings(save: (String, AnyView, Bool) -> Void) {
        func status(_ failure: AgentGrokServer.Failure? = nil, team: AgentXAITeam.Failure? = nil, added: Bool = false,
                    checking: Bool = false) -> AgentGrokStatus {
            var status = AgentGrokStatus()
            status.checking = checking
            status.checkedAt = now.addingTimeInterval(-60)
            status.failure = failure
            status.team = AgentGrokStatus.Team(added: added, checking: false, checkedAt: now.addingTimeInterval(-180), failure: team)
            return status
        }
        for dark in [true, false] {
            let look = dark ? "dark" : "light"
            save("settings-no-key-\(look)", AnyView(GrokAccountSettings(status: status(), teamAdded: false)), dark)
            save("settings-key-\(look)", AnyView(GrokAccountSettings(status: status(added: true), teamAdded: true)), dark)
        }
        // The agents' lists, whose one-color marks must show on light too.
        let sessions = FeatureStrings.notchClaudeSessions(L10n.shared.language)
        for dark in [true, false] {
            save("settings-session-agents-\(dark ? "dark" : "light")", AnyView(VStack(alignment: .leading, spacing: 10) {
                ForEach(ClaudeSessionProvider.hookAgents, id: \.self) { NotchSessionsAgentSettingsRow(provider: $0, text: sessions) }
            }), dark)
            save("settings-ai-agents-\(dark ? "dark" : "light")", AnyView(NotchAgentsSettingsControls()), dark)
        }
        for dark in [true, false] {
            save("settings-no-ask-\(dark ? "dark" : "light")", AnyView(VStack(spacing: 8) {
                SessionAutoModeSettings()
                SessionAlwaysProceedSettings()
            }), dark)
        }
        save("settings-locked-dark", AnyView(GrokAccountSettings(status: status(team: .locked, added: true, checking: true), teamAdded: true)), true)
        save("settings-grok-off-dark", AnyView(GrokAccountSettings(status: AgentGrokStatus(), showsPlan: false, teamAdded: true)), true)
        save("settings-problems-dark", AnyView(GrokAccountSettings(status: status(.needsSignIn, team: .notAllowed, added: true), teamAdded: true)), true)
    }
}
#endif
