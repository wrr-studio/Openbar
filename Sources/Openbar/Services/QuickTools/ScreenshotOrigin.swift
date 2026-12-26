// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import ApplicationServices
import Darwin

/// Which session a captured window belongs to (#659), so that a screenshot's
/// Send to session starts on it: the session that started the window's app,
/// the one whose server the browser shows, the one whose project or name the
/// window's title carries, or the one that runs in it. Read on this Mac as
/// the screenshot is taken and kept with it; nothing is asked of the network,
/// and no permission is asked for. Kept in step with capture/origin.rs (origin_cases.json).
enum ScreenshotOrigin {
    /// What is known of the window a screenshot was taken of.
    struct Facts: Equatable, Sendable {
        var title = ""
        var pid: Int32 = 0
        /// What its address bar says, for a browser that tells.
        var address: String?
        /// The local ports its app is connected to.
        var ports: [Int] = []
        /// Its app and everything under it.
        var app: [Int32] = []
    }

    /// A session as far as a window can point at it.
    struct Candidate: Equatable, Sendable {
        let id: String
        /// The process showing it; 0 when it runs elsewhere.
        var pid: Int32 = 0
        /// Its project, folder, title and name.
        var names: [String] = []
        /// The ports its commands listen on.
        var ports: [Int] = []
        /// The processes under its commands.
        var processes: [Int32] = []
    }

    /// The sessions the window points at, by the surest sign that names any.
    static func sessions(of facts: Facts, among candidates: [Candidate]) -> [String] {
        let those = { (test: (Candidate) -> Bool) in candidates.filter(test).map(\.id) }
        if facts.pid > 1 {
            let started = those { $0.processes.contains(facts.pid) }
            if !started.isEmpty { return started }
        }
        let served: [String]
        if let address = facts.address {
            // Another tab's server says nothing of a page from elsewhere.
            served = localPort(address).map { port in those { $0.ports.contains(port) } } ?? []
        } else {
            served = those { $0.ports.contains(where: facts.ports.contains) }
        }
        if !served.isEmpty { return served }
        let parts = titleParts(facts.title)
        let named = those { $0.names.contains { parts.contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) } }
        if !named.isEmpty { return named }
        // Its own terminal, or the editor it runs in, whatever the title says.
        return those { $0.pid > 1 && facts.app.contains($0.pid) }
    }

    /// The port of an address on this Mac; nil for any other address.
    static func localPort(_ address: String) -> Int? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        var secure = false
        var rest = Substring(address)
        if let scheme = address.range(of: "://") {
            switch address[..<scheme.lowerBound] {
            case "http": break
            case "https": secure = true
            default: return nil
            }
            rest = address[scheme.upperBound...]
        }
        let authority = rest.prefix { !"/?#".contains($0) }
        let host: Substring
        var port: Substring?
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            host = authority[authority.index(after: authority.startIndex)..<close]
            let after = authority[authority.index(after: close)...]
            if after.hasPrefix(":") { port = after.dropFirst() }
        } else if let colon = authority.firstIndex(of: ":") {
            host = authority[..<colon]
            port = authority[authority.index(after: colon)...]
        } else {
            host = authority
        }
        let name = host.lowercased()
        let local = ["localhost", "0.0.0.0", "::1"].contains(name) || name.hasSuffix(".localhost")
            || (name.hasPrefix("127.") && name.split(separator: ".", omittingEmptySubsequences: false).count == 4)
        guard local else { return nil }
        guard let port else { return secure ? 443 : 80 }
        return UInt16(port).map(Int.init)
    }

    /// A title's parts, as editors and terminals join them ("cart.ts — shop
    /// — Cursor"), lowercased and without the marks around them.
    static func titleParts(_ title: String) -> [String] {
        var line = title
        for joint in [" — ", " – ", " | ", " · ", " • "] { line = line.replacingOccurrences(of: joint, with: " - ") }
        return line.components(separatedBy: " - ").compactMap { part in
            var part = String(part.drop { !$0.isLetter && !$0.isNumber && !"._~@#([".contains($0) })
            while part.hasSuffix(" (Workspace)") { part.removeLast(" (Workspace)".count) }
            part = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return part.isEmpty ? nil : part
        }
    }

    // MARK: The window

    /// One window on the screen, front to back, in Quartz's coordinates.
    struct Window: Equatable, Sendable {
        let pid: Int32
        let title: String
        let bounds: CGRect
    }

    /// The window a capture shows: the frontmost that fills at least half of
    /// it, else the one with the most of it; nil when none has a tenth.
    static func window(under area: CGRect, among windows: [Window]) -> Window? {
        guard area.width > 0, area.height > 0 else { return nil }
        let whole = area.width * area.height
        // What a window in front covers is not the one behind it's: near enough by the first to fill half.
        let shares = windows.map { window -> (Window, CGFloat) in
            let shared = window.bounds.intersection(area)
            return (window, shared.isNull ? 0 : shared.width * shared.height / whole)
        }
        if let front = shares.first(where: { $0.1 >= 0.5 }) { return front.0 }
        return shares.filter { $0.1 >= 0.1 }.max { $0.1 < $1.1 }?.0
    }

    /// The windows on the screen now, the island's own and the system's left out.
    static func windows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != getpid(),
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary) else { return nil }
            return Window(pid: pid, title: info[kCGWindowName as String] as? String ?? "", bounds: bounds)
        }
    }

    /// The facts of the window under a capture's area, given in AppKit's
    /// coordinates: read off the main thread, a moment at most, as a hung app
    /// answers nothing.
    static func watch(_ area: CGRect) -> Task<Facts?, Never>? {
        // Quartz counts from the top of the display the menu bar is on.
        guard area.width > 0, area.height > 0, let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let quartz = CGRect(x: area.minX, y: top - area.maxY, width: area.width, height: area.height)
        // Which window it was is settled now, before the preview or another window comes up.
        guard let window = window(under: quartz, among: windows()) else { return nil }
        return Task.detached(priority: .userInitiated) { facts(of: window) }
    }

    private static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.google.Chrome.beta",
        "com.google.Chrome.canary", "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "company.thebrowser.Browser", "company.thebrowser.dia",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "app.zen-browser.zen", "com.kagi.kagimacOS",
        "ai.perplexity.comet", "com.openai.atlas",
    ]

    private static func facts(of window: Window) -> Facts {
        let bundle = NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier ?? ""
        let app = window.pid > 1 ? SessionRunning.Platform.table().tree(window.pid) : []
        return Facts(title: window.title, pid: window.pid,
                     address: browsers.contains(bundle) ? address(of: window) : nil,
                     ports: connectedPorts(of: app), app: app)
    }

    /// What page a browser's window shows, where Openbar may read it already:
    /// the permission is never asked for here.
    private static func address(of window: Window) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        let own = windows.first { attribute($0, kAXTitleAttribute) as? String == window.title && !window.title.isEmpty }
            ?? windows.first { frame(of: $0).map { abs($0.minX - window.bounds.minX) < 2 && abs($0.minY - window.bounds.minY) < 2 } == true }
        guard let own else { return nil }
        if let document = attribute(own, kAXDocumentAttribute) as? String, isWebAddress(document) { return document }
        // Else the page inside it: the first web area, looked for a little way down.
        var look = [own]
        var seen = 0
        while !look.isEmpty, seen < 300 {
            let element = look.removeFirst()
            seen += 1
            if attribute(element, kAXRoleAttribute) as? String == "AXWebArea" {
                let address = (attribute(element, kAXURLAttribute) as? URL)?.absoluteString
                return address.flatMap { isWebAddress($0) ? $0 : nil }
            }
            look += attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return nil
    }

    private static func isWebAddress(_ text: String) -> Bool { text.hasPrefix("http://") || text.hasPrefix("https://") }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = attribute(element, kAXPositionAttribute), let size = attribute(element, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// The ports on this Mac an app and what it started are connected to: a
    /// browser reaches a local server from a helper of its own.
    private static func connectedPorts(of app: [Int32]) -> [Int] {
        Array(Set(app.flatMap(SessionRunning.Platform.connected))).sorted()
    }

    /// The sessions the captured window belongs to, by what they left running
    /// and are called.
    static func sessions(of facts: Facts, in sessions: [ClaudeSession], name: (ClaudeSession) -> String) -> [String] {
        let processes = facts.pid > 1 ? SessionRunning.processes() : [:]
        return self.sessions(of: facts, among: sessions.map { session in
            Candidate(id: session.id, pid: session.host.remoteAlias == nil ? session.pid : 0,
                      names: [session.project, (session.cwd as NSString).lastPathComponent, session.title ?? "", session.name,
                              name(session)].filter { !$0.isEmpty },
                      ports: session.running.flatMap(\.ports), processes: processes[session.id] ?? [])
        })
    }
}
