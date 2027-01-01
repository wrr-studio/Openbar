// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import Foundation

/// macOS 27.3 moved the permission to work with other apps and lets the
/// person allow it for chosen apps or folders only (#656).
enum PermissionScopeTests {
    static func run(_ suite: TestSuite) {
        links(suite)
        states(suite)
        folders(suite)
        refusals(suite)
        features(suite)
        words(suite)
    }

    private static func links(_ suite: TestSuite) {
        let old = "x-apple.systempreferences:com.apple.preference.security?"
        let new = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?"
        for pane in ["Privacy_AllFiles", "Privacy_Accessibility"] {
            suite.expect(PrivacySettings.url(for: pane, scoped: true).absoluteString == new + pane,
                         "\(pane) opens through the extension on macOS 27.3")
        }
        for pane in ["Privacy_AllFiles", "Privacy_Accessibility", "Privacy_ScreenCapture", "Privacy_Camera"] {
            suite.expect(PrivacySettings.url(for: pane, scoped: false).absoluteString == old + pane,
                         "\(pane) keeps its link up to macOS 27.2")
        }
        suite.expect(PrivacySettings.url(for: "Privacy_ScreenCapture", scoped: true).absoluteString
                        == old + "Privacy_ScreenCapture",
                     "pages macOS 27.3 left alone keep their link")
    }

    private static func states(_ suite: TestSuite) {
        typealias Case = (trusted: Bool, everyApp: Bool?, scope: AccessibilityScope)
        let cases: [Case] = [
            (false, nil, .missing), (false, false, .missing), (false, true, .missing),
            (true, nil, .granted), (true, false, .partial), (true, true, .granted),
        ]
        for item in cases {
            let scope = AccessibilityScope.resolve(trusted: item.trusted) { item.everyApp }
            suite.expect(scope == item.scope,
                         "trusted \(item.trusted), every app \(String(describing: item.everyApp)) is \(item.scope)")
        }
        var asked = false
        _ = AccessibilityScope.resolve(trusted: false) { asked = true; return true }
        suite.expect(!asked, "a missing permission asks nothing further")
        suite.expect(AccessibilityScope.partial.isGranted && !AccessibilityScope.partial.coversEveryApp
                        && !AccessibilityScope.missing.isGranted && AccessibilityScope.granted.coversEveryApp,
                     "chosen apps count as given, not as every app")
    }

    private static func folders(_ suite: TestSuite) {
        func access(_ scoped: Bool, _ preflight: Bool?, _ readable: [Bool]) -> DiskAccess {
            DiskAccess.resolve(scoped: scoped, preflight: preflight, readable: readable)
        }
        suite.expect(access(false, nil, [false, true]) == .granted && access(false, nil, [false]) == .missing
                        && access(false, nil, []) == .missing,
                     "before macOS 27.3 one readable folder proves the whole grant")
        suite.expect(access(true, false, [false, true]) == .partial && access(true, nil, [false, true]) == .partial,
                     "one chosen folder is not Full Disk Access")
        suite.expect(access(true, true, [false]) == .granted && access(true, nil, [true, true]) == .granted,
                     "the system's answer comes first, then every folder opening")
        suite.expect(access(true, false, [false]) == .missing && access(true, nil, []) == .missing,
                     "nothing readable is no access")
    }

    private static func refusals(_ suite: TestSuite) {
        suite.expect(AppAccess.isDenied(scope: .partial) { .apiDisabled }, "an app left out refuses")
        for error in [AXError.success, .cannotComplete, .noValue, .attributeUnsupported] {
            suite.expect(!AppAccess.isDenied(scope: .partial) { error }, "error \(error.rawValue) is no refusal")
        }
        for scope in [AccessibilityScope.missing, .granted] {
            var asked = false
            suite.expect(!AppAccess.isDenied(scope: scope) { asked = true; return .apiDisabled } && !asked,
                         "only chosen apps can leave one out")
        }
    }

    private static func features(_ suite: TestSuite) {
        for feature in [AppFeature.switcher, .textSnippets, .superKey, .middleClick, .quitWindowProtection,
                        .keyboardDebounce, .mouseClickDebounce, .smoothScroll, .finderRename, .radialMenu] {
            suite.expect(feature.needsEveryApp, "\(feature.rawValue) needs every app")
        }
        for feature in [AppFeature.windowLayout, .autoQuit, .notchNotifications, .screenshot, .cleaner] {
            suite.expect(!feature.needsEveryApp, "\(feature.rawValue) doesn't need every app")
        }
    }

    private static func words(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.permissionScope(language), name = language.rawValue
            let fresh = text.steps(widening: false), wider = text.steps(widening: true)
            suite.expect(fresh.count == 4 && wider.count == 3
                            && [fresh[0], wider[0]].allSatisfy { $0 == "\(text.privacy) › \(text.appControl)" },
                         "\(name): the steps start with the page")
            suite.expect(fresh[1].contains("+") && wider[1].contains("+") && wider[1].contains("−"),
                         "\(name): the steps name the buttons of the list")
            suite.expect(text.denied("Safari").contains("Safari") && !text.denied("Safari").contains("%"),
                         "\(name): the notice names the app")
            suite.expect(text.uses.contains(text.appControl) && text.diskSteps.contains(text.fullDisk),
                         "\(name): the captions name their page")
            let all = fresh + wider + [text.staleHint, text.partial, text.partialFolders, text.partialNote,
                                       text.everyAppNote, text.diskHint]
            suite.expect(all.allSatisfy { !$0.isEmpty }, "\(name): nothing is empty")
        }
        let pages = Set(AppLanguage.allCases.map { FeatureStrings.permissionScope($0).appControl })
        suite.expect(pages.count == AppLanguage.allCases.count, "every language has its own name of the page")
    }
}
