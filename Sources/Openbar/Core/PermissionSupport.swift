// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Foundation

/// How far the permission to work with other apps reaches. Up to macOS 27.2 it
/// is everything or nothing; 27.3 lets the person allow it for chosen apps.
enum AccessibilityScope: Equatable {
    case missing, partial, granted

    /// A partial grant still works in the apps the person chose.
    var isGranted: Bool { self != .missing }
    var coversEveryApp: Bool { self == .granted }

    /// `everyApp` is nil where the system can't tell the two grants apart.
    static func resolve(trusted: Bool, everyApp: () -> Bool?) -> Self {
        guard trusted else { return .missing }
        return everyApp() == false ? .partial : .granted
    }

    /// Public constants of the 27.3 SDK, looked up while running so the app
    /// still builds with an older one.
    private static func constant(_ name: String) -> CFString? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return symbol.load(as: Unmanaged<CFString>?.self)?.takeUnretainedValue()
    }

    private static let targetKey = constant("kAXTrustedCheckOptionTargetBundleIdentifier")
    private static let everyTarget = constant("kAXTrustedCheckTargetAllApplications")

    /// Never prompts; safe to call from any thread.
    static func current() -> Self {
        resolve(trusted: AXIsProcessTrusted()) {
            guard PrivacySettings.supportsScopedAccess, let targetKey, let everyTarget else { return nil }
            return AXIsProcessTrustedWithOptions([targetKey as String: everyTarget] as CFDictionary)
        }
    }
}

enum PrivacySettings {
    /// Whether this macOS lets the person allow chosen apps or folders only.
    static var supportsScopedAccess: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    static let overview = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!

    /// macOS 27.3 dropped the old link to Full Disk Access. The link of the
    /// extension may stop at the Privacy & Security overview, so the words
    /// beside the button name the page too.
    static func url(for pane: String, scoped: Bool = supportsScopedAccess) -> URL {
        if scoped, pane == "Privacy_AllFiles" || pane == "Privacy_Accessibility" {
            return URL(string: "\(overview.absoluteString)?\(pane)")!
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
    }
}

enum DiskAccess: Equatable {
    case missing, partial, granted

    /// `preflight` is the system's own answer, nil when it gives none;
    /// `readable` tells which of the protected folders on this Mac opened.
    /// Before 27.3 one readable folder proves the whole grant. From 27.3 it
    /// may be the only folder the person chose.
    static func resolve(scoped: Bool, preflight: Bool?, readable: [Bool]) -> Self {
        let any = readable.contains(true)
        guard scoped else { return any ? .granted : .missing }
        if preflight ?? (any && !readable.contains(false)) { return .granted }
        return any ? .partial : .missing
    }

    /// Asks the privacy service about this app; it never prompts.
    static func preflight() -> Bool? {
        typealias Check = @convention(c) (CFString, CFDictionary?) -> Int32
        guard let framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
              let symbol = dlsym(framework, "TCCAccessPreflight") else { return nil }
        switch unsafeBitCast(symbol, to: Check.self)("kTCCServiceSystemPolicyAllFiles" as CFString, nil) {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }
}

/// Whether one app is left out of a partial grant.
enum AppAccess {
    static func isDenied(scope: AccessibilityScope, answer: () -> AXError) -> Bool {
        scope == .partial && answer() == .apiDisabled
    }

    /// Told about a refusal on the main thread; the app sets it at launch.
    static var onDenied: (pid_t) -> Void = { _ in }

    /// Call it where a feature got nothing from an app, from any thread. It
    /// does nothing unless the permission is the reason.
    static func report(pid: pid_t) {
        guard isDenied(pid: pid) else { return }
        DispatchQueue.main.async { onDenied(pid) }
    }

    /// For keys sent to whatever app is in front.
    static func reportFrontmost() {
        if let app = NSWorkspace.shared.frontmostApplication { report(pid: app.processIdentifier) }
    }

    /// Asks the app itself. An app that is busy or has no window answers with
    /// another error, which doesn't count as a refusal.
    static func isDenied(pid: pid_t) -> Bool {
        // Asking this process about itself from the main thread can deadlock.
        guard pid != ProcessInfo.processInfo.processIdentifier else { return false }
        return isDenied(scope: .current()) {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.35)
            var value: CFTypeRef?
            // Windows, never the role: a Chromium app answers that one by
            // building its whole accessibility tree from then on (#953).
            return AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
        }
    }
}

extension AppFeature {
    /// Features that listen to the keyboard or the pointer, which macOS gives
    /// only together with every app. The others work in the chosen apps.
    var needsEveryApp: Bool {
        switch self {
        case .windowLayout, .autoQuit, .notch, .notchNotifications, .screenRecorder, .commandBar, .pastePlain:
            return false
        default:
            return permissions.contains(.accessibility)
        }
    }
}
