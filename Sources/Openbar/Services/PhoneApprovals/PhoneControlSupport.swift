// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Session control from the phone (#497): /mode, /compact, /usage and
/// /resume. The rules here are kept in step with phone/control.rs on
/// Windows and Linux (control_cases.json beside phone_cases.json).

/// A mode the phone can put a session in. Never bypass, never auto: those
/// stay the person's to turn on at the computer.
enum PhoneMode: String, CaseIterable, Equatable {
    case normal = "default"
    case acceptEdits
    case plan

    var title: String {
        switch self {
        case .normal: return "Default"
        case .acceptEdits: return "Accept edits"
        case .plan: return "Plan"
        }
    }

    /// Its name for a session: Codex's second mode runs commands without
    /// asking too, not edits alone, so it's "Auto-accept" there.
    func title(codex: Bool) -> String { codex && self == .acceptEdits ? "Auto-accept" : title }
}

/// The mode Claude Code's footer shows under its prompt.
enum ClaudeFooterMode: String, Equatable {
    case normal = "default"
    case acceptEdits, plan, bypass, auto

    var title: String {
        switch self {
        case .normal: return "Default"
        case .acceptEdits: return "Accept edits"
        case .plan: return "Plan"
        case .bypass: return "Bypass permissions"
        case .auto: return "Auto"
        }
    }

    /// A mode the phone never leaves a session in: only the person turns
    /// these on, at the computer.
    var risky: Bool { self == .bypass || self == .auto }
}

/// How a mode change from the phone went.
enum PhoneModeResult: Equatable {
    case switched
    /// It was in that mode already: nothing was pressed or typed.
    case already
    /// Nothing said it switched in time, or its footer never showed it.
    case unchanged
    case refused(ClaudeSessionStop.Refusal)
    /// Shift+Tab was pressed but the run was cut short: the mode it shows.
    case stopped(ClaudeFooterMode)
    /// Shift+Tab was pressed and then the screen couldn't be read.
    case lost
}

enum PhoneModeSwitch {
    /// Shift+Tab goes default → accept edits → plan → (bypass) → (auto) →
    /// default, so this many presses always come back around.
    static let cycleLimit = 5

    /// Claude Code's mode from its screen: what the footer under the prompt
    /// box says ("plan mode on", "accept edits on"), default when it shows
    /// its plain footer ("? for shortcuts") and none of them. Nil when the
    /// screen shows no prompt box to read, so nothing can be told.
    static func claudeMode(_ lines: [String]) -> ClaudeFooterMode? {
        let trimmed = lines.map { $0.trimmingCharacters(in: .whitespaces) }
        // The footer is what comes after the prompt box's last edge, which
        // keeps the agent's own words (that may say "plan mode on") out.
        guard let edge = trimmed.lastIndex(where: isBoxEdge) else { return nil }
        let footer = trimmed[(edge + 1)...].map { $0.lowercased() }.filter { !$0.isEmpty }
        for line in footer {
            if line.contains("plan mode on") { return .plan }
            if line.contains("accept edits on") { return .acceptEdits }
            if line.contains("bypass permissions on") { return .bypass }
            if line.contains("auto mode on") { return .auto }
            // Claude Code 2.1.3 names its default "manual mode".
            if line.contains("manual mode on") { return .normal }
        }
        // A plain footer, or none: still the prompt box, so default.
        if footer.isEmpty || footer.contains(where: { $0.contains("for shortcuts") || $0.contains("shift+tab") }) {
            return .normal
        }
        return nil
    }

    /// A line that closes Claude Code's prompt box: its rounded corner or a
    /// rule of box-drawing dashes.
    private static func isBoxEdge(_ line: String) -> Bool {
        if line.hasPrefix("╰") { return true }
        let dashes = line.filter { $0 == "─" || $0 == "━" }.count
        return dashes >= 20 && dashes * 10 >= line.count * 9
    }

    /// How often an unreadable screen is read again before giving up on it.
    static let readTries = 3

    /// Shift+Tab until the footer shows the target. The screen is read
    /// before every press (again, up to `readTries` times, while it can't
    /// be read) and the session checked right before it, so no key goes
    /// blind or lands on a dialog. A run cut short after a press says where
    /// it stopped; one cut short in bypass or auto, or past the cycle's
    /// length there, presses on to a safe mode while it may, else says it
    /// was left there.
    static func drive(target: PhoneMode, read: () -> ClaudeFooterMode?, refusal: () -> ClaudeSessionStop.Refusal?,
                      press: () -> Bool, wait: () -> Void) -> PhoneModeResult {
        var presses = 0
        while true {
            var current = read()
            var tries = 1
            while current == nil, tries < readTries {
                wait()
                current = read()
                tries += 1
            }
            guard let current else { return presses == 0 ? .unchanged : .lost }
            if current.rawValue == target.rawValue { return presses == 0 ? .already : .switched }
            if presses >= cycleLimit, !current.risky || presses >= 2 * cycleLimit { return .stopped(current) }
            if let refusal = refusal() { return presses == 0 ? .refused(refusal) : .stopped(current) }
            guard press() else { return presses == 0 ? .refused(.unreachable) : .stopped(current) }
            presses += 1
            wait()
        }
    }

    /// Whether the session's mode can be cycled from the phone: its screen
    /// read and Shift+Tab pressed alone. Not Terminal (its every key comes
    /// with a Return), nor a terminal whose screen the island can't read.
    static func cycles(_ host: ClaudeSessionHost) -> Bool {
        switch host {
        case .iterm, .tmux, .wezterm, .background: return true
        case .kitty(_, let socket): return socket != nil
        default: return false
        }
    }

    /// Whether `/plan`, typed, turned plan mode on: Claude Code writes the
    /// command and what it answered to its transcript.
    static func planOutcome(_ tail: String) -> Bool? {
        guard let command = tail.range(of: "<command-name>/plan</command-name>") else { return nil }
        let after = tail[command.upperBound...]
        guard let output = after.range(of: "<local-command-stdout>") else { return nil }
        return after[output.upperBound...].lowercased().contains("plan mode")
    }

    /// A Codex thread's settings for a mode, from its next turn: Default asks
    /// before what it may not do alone, Accept edits never asks; both write
    /// in the workspace only, never with full access. Nil for a mode Codex
    /// doesn't take from the phone.
    static func codexSettings(thread: String, mode: PhoneMode) -> [String: Any]? {
        let sandbox: [String: Any] = ["type": "workspaceWrite"]
        switch mode {
        case .normal: return ["threadId": thread, "approvalPolicy": "on-request", "sandboxPolicy": sandbox]
        case .acceptEdits: return ["threadId": thread, "approvalPolicy": "never", "sandboxPolicy": sandbox]
        case .plan: return nil
        }
    }

    /// The modes offered for a session: all three where they can be cycled,
    /// Plan alone where `/plan` can only be typed; Codex's two.
    static func offered(claudeCycles: Bool?, codex: Bool) -> [PhoneMode] {
        if codex { return [.normal, .acceptEdits] }
        guard let claudeCycles else { return [] }
        return claudeCycles ? [.normal, .acceptEdits, .plan] : [.plan]
    }
}

/// /usage: the island's plan limits, as the phone reads them.
struct PhoneUsageWindow: Equatable {
    enum Kind: String { case session, weekly, other }
    var kind: Kind
    var minutes: Int?
    var scope: String?
    var usedPercent: Double
    var resetsAt: Date?
    /// What a limit in money is for, which has no length of its own (#602).
    var name: String? = nil

    /// Its name on the phone, in English as the phone speaks.
    static func name(_ window: AgentLimitWindow) -> String? {
        guard window.spend != nil else { return nil }
        return window.id == AgentGrokServer.payAsYouGo ? "Pay as you go" : "API spending limit"
    }
}

struct PhoneUsageEntry: Equatable {
    var agent: String
    var account: String?
    var plan: String?
    var observedAt: Date
    var windows: [PhoneUsageWindow]
}

enum PhoneUsage {
    /// A reading older than this may no longer hold.
    static let staleAfter: TimeInterval = 30 * 60

    /// One block per reading: the agent, its account and plan and when it
    /// was read, then a line per window, as used or as left. `reads`: limits
    /// are read at all; with none to show, the answer says which it is.
    static func message(_ entries: [PhoneUsageEntry], now: Date, used: Bool, reads: Bool = true,
                        timeZone: TimeZone = .current) -> String {
        guard !entries.isEmpty else { return reads ? none : off }
        // As many readings as fit one message, well under Telegram's 4096; the rest counted.
        var blocks: [String] = []
        var size = 0
        for (index, entry) in entries.enumerated() {
            let block = self.block(entry, now: now, used: used, timeZone: timeZone)
            let more = entries.count - index - 1
            let tail = more > 0 ? "\n\n… and \(more) more".utf16.count : 0
            if !blocks.isEmpty, size + 2 + block.utf16.count + tail > limit {
                blocks.append("… and \(entries.count - index) more")
                break
            }
            size += (blocks.isEmpty ? 0 : 2) + block.utf16.count
            blocks.append(block)
        }
        return blocks.joined(separator: "\n\n")
    }

    /// The longest /usage message: Telegram takes 4096 characters.
    static let limit = 3600

    static let none = "No plan limits read yet. They come once Claude Code, Codex or Grok CLI is signed in, or with a Codex turn."
    /// Nothing reads plan limits: the island is off, or the AI section and
    /// Sessions' plan limits both are (the same rule on Windows and Linux).
    static let off = "Plan limits aren’t read on the computer now: they need the island on, with its AI section or Sessions’ plan limits, in Settings."

    static func block(_ entry: PhoneUsageEntry, now: Date, used: Bool, timeZone: TimeZone) -> String {
        var head = "<b>\(PhoneHTML.escape(entry.agent))</b>"
        for part in [entry.account, entry.plan].compactMap({ $0 }) where !part.isEmpty {
            head += " · " + PhoneHTML.escape(part)
        }
        let age = now.timeIntervalSince(entry.observedAt)
        head += " · checked " + ago(age)
        if age > staleAfter { head += " (old)" }
        var lines = [head]
        for window in entry.windows {
            let label = PhoneHTML.escape(self.label(window))
            if let resets = window.resetsAt, resets <= now {
                lines.append("\(label) · renewed since")
                continue
            }
            let percent = Int(min(100, max(0, used ? window.usedPercent : 100 - window.usedPercent)).rounded())
            var line = "\(label) \(percent)% \(used ? "used" : "left")"
            if let resets = window.resetsAt { line += " · resets " + resetText(resets, now: now, timeZone: timeZone) }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// "5 h", "Week", "Week · Opus".
    static func label(_ window: PhoneUsageWindow) -> String {
        if let name = window.name { return name }
        let base: String
        switch window.kind {
        case .session: base = span(window.minutes ?? 300)
        case .weekly: base = "Week"
        case .other: base = window.minutes.map(span) ?? "Other"
        }
        guard let scope = window.scope?.trimmingCharacters(in: .whitespaces), !scope.isEmpty else { return base }
        return "\(base) · \(scope)"
    }

    private static func span(_ minutes: Int) -> String {
        if minutes % 1440 == 0, minutes >= 1440 { return "\(minutes / 1440) d" }
        if minutes % 60 == 0, minutes >= 60 { return "\(minutes / 60) h" }
        return "\(minutes) min"
    }

    static func ago(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60
        if hours < 48 { return "\(hours) h ago" }
        return "\(hours / 24) days ago"
    }

    /// A reset as short as it can be told, in English as the phone speaks:
    /// "17:30" today, "Thu 09:00" within the week, "20 Dec 09:00" after.
    static func resetText(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        formatter.dateFormat = days == 0 ? "HH:mm" : days < 7 ? "EEE HH:mm" : "d MMM HH:mm"
        return formatter.string(from: date)
    }
}

/// /resume: the rows Recent lists, as the phone offers them.
enum PhoneResume {
    /// The most rows one message offers.
    static let limit = 8

    /// A row's button: its number and name, clipped.
    static func button(_ index: Int, name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = name.count > 48 ? String(name.prefix(47)) + "…" : name
        return "\(index + 1). \(clipped)"
    }

    /// What the list says of a row: agent, name and project.
    static func line(_ index: Int, agent: String, name: String, project: String) -> String {
        var line = "\(index + 1). <b>\(PhoneHTML.escape(agent))</b> · \(PhoneHTML.escape(name))"
        if !project.isEmpty, project != name { line += " · " + PhoneHTML.escape(project) }
        return line
    }

    /// Whether resuming in the background needs a prompt first: Codex goes
    /// on only with one; Claude Code picks up where it stopped.
    static func needsPrompt(codex: Bool, background: Bool) -> Bool { codex && background }
}

/// What the phone says for /mode, /compact, /usage and /resume (#497).
extension PhoneMessages {
    static func whichMode(for name: String) -> String { "Which mode for <b>\(PhoneHTML.escape(name))</b>?" }
    static let modeWhere = "Write /mode in a session’s thread, or reply to one of its messages with it."
    static func modeCant(_ name: String) -> String {
        "The mode of \(PhoneHTML.escape(name)) can’t be changed from the phone."
    }
    static func modeSet(_ name: String, to mode: PhoneMode, nextTurn: Bool) -> String {
        nextTurn ? "\(PhoneHTML.escape(name)) goes on in <b>\(mode.title(codex: true))</b> mode from its next turn."
            : "\(PhoneHTML.escape(name)) is in <b>\(mode.title)</b> mode now."
    }
    static func modeAlready(_ name: String, _ mode: PhoneMode) -> String {
        "\(PhoneHTML.escape(name)) is already in <b>\(mode.title)</b> mode."
    }
    /// A run of Shift+Tab cut short: where the session is now.
    static func modeStopped(_ name: String, at footer: ClaudeFooterMode, target: PhoneMode) -> String {
        footer.risky
            ? "\(PhoneHTML.escape(name)) was left in <b>\(footer.title)</b> mode. Check it on the computer."
            : "\(PhoneHTML.escape(name)) stopped in <b>\(footer.title)</b> mode, not <b>\(target.title)</b>."
    }
    static func modeLost(_ name: String) -> String {
        "\(PhoneHTML.escape(name)) may be in another mode now. Check it on the computer."
    }
    static func modeUnchanged(_ name: String) -> String {
        "\(PhoneHTML.escape(name)) didn’t switch. Check its mode on the computer."
    }
    static func modeRefused(_ refusal: ClaudeSessionStop.Refusal, name: String) -> String {
        switch refusal {
        case .working: return "\(PhoneHTML.escape(name)) is working. Change its mode once its turn ends."
        case .waiting: return "\(PhoneHTML.escape(name)) is waiting on a request. Answer that first."
        case .idle, .unreachable: return "Couldn’t reach \(PhoneHTML.escape(name)). Look at it on the computer."
        }
    }

    static let compactWhere = "Write /compact in a session’s thread, or reply to one of its messages with it."
    static func compacting(_ name: String) -> String { "Compacting \(PhoneHTML.escape(name))’s conversation." }
    static func compactCant(_ name: String) -> String {
        "\(PhoneHTML.escape(name))’s conversation can’t be compacted from the phone."
    }
    static func compactRefused(_ refusal: ClaudeSessionStop.Refusal, name: String) -> String {
        switch refusal {
        case .working: return "\(PhoneHTML.escape(name)) is working. Compact it once its turn ends."
        case .waiting: return "\(PhoneHTML.escape(name)) is waiting on a request. Answer that first."
        case .idle, .unreachable: return "Couldn’t reach \(PhoneHTML.escape(name)). Look at it on the computer."
        }
    }

    static let resumeWhich = "Resume which session?"
    static let resumeNone = "There’s nothing to resume. Sessions that ended show up here."
    static func resumeHow(_ name: String) -> String { "Resume <b>\(PhoneHTML.escape(name))</b> how?" }
    static let resumeBackground = "In the background"
    static let resumeTerminal = "In a terminal"
    static func resumePrompt(_ name: String) -> String {
        "Send the prompt <b>\(PhoneHTML.escape(name))</b> goes on with."
    }
    static func resumed(_ name: String, background: Bool) -> String {
        background
            ? "Resumed <b>\(PhoneHTML.escape(name))</b> in the background. Its thread shows up here once it’s running."
            : "Resumed <b>\(PhoneHTML.escape(name))</b> in a terminal on the computer. Its thread shows up here once it’s running."
    }
    static func resumeFailed(_ problem: String) -> String { "Couldn’t resume it: \(PhoneHTML.escape(problem))" }
}

/// An answer given once: the first of the real one and, after a while,
/// `otherwise` (Codex not answering at all).
enum PhoneOnce {
    private final class Given: @unchecked Sendable {
        private let lock = NSLock()
        private var given = false

        func first() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if given { return false }
            given = true
            return true
        }
    }

    static func within<T>(_ seconds: TimeInterval, otherwise late: T,
                          _ done: @escaping (T) -> Void) -> (T) -> Void {
        let given = Given()
        nonisolated(unsafe) let done = done
        nonisolated(unsafe) let late = late
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
            if given.first() { done(late) }
        }
        return { value in
            if given.first() { done(value) }
        }
    }
}
