// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// AppKit describes a non-activating panel as a system dialog, which tiling
/// window managers track and list on whichever space is current. The shared
/// panel class is compiled here and created deferred, so no window is shown;
/// each floating surface's own file is read for the class it builds.
enum OverlayPanelTests {
    static func run(_ suite: TestSuite) {
        // The Clipboard History window keeps a title bar strip to drag it by.
        for style: NSWindow.StyleMask in [[.borderless, .nonactivatingPanel],
                                          [.titled, .closable, .fullSizeContentView, .nonactivatingPanel]] {
            let overlay = OverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40),
                                       styleMask: style, backing: .buffered, defer: true)
            suite.expect(overlay.accessibilitySubrole() == .unknown,
                         "a floating overlay describes itself as an undescribed window, so window managers skip it")
            suite.expect(overlay.accessibilityRole() == .window && overlay.isAccessibilityElement(),
                         "a floating overlay stays an accessible window for assistive technology")
        }

        resizing(suite)

        // HUDs, previews, pickers and the menu's positioning helper: none is a
        // document window, and each floats over other apps' windows.
        let surfaces = [
            "Sources/Openbar/App/AppDelegate.swift",
            "Sources/Openbar/UI/PermissionGuideOverlay.swift",
            "Sources/Openbar/UI/QuitProtection/QuitProtectionHUD.swift",
            "Sources/Openbar/Services/QuickTools/QuickToolHUD.swift",
            "Sources/Openbar/Services/QuickTools/QuickLauncherService.swift",
            "Sources/Openbar/Services/QuickTools/CameraPreviewService.swift",
            "Sources/Openbar/Services/QuickTools/RecentCaptureService.swift",
            "Sources/Openbar/Services/QuickTools/ScreenshotSelectionController.swift",
            "Sources/Openbar/Services/QuickTools/ScreenshotQuickPreviewController.swift",
            "Sources/Openbar/Services/QuickTools/ScreenshotPinController.swift",
            "Sources/Openbar/Services/QuickTools/QRResultController.swift",
            "Sources/Openbar/Services/QuickTools/ScratchpadService.swift",
            "Sources/Openbar/Services/Snippets/SnippetLibraryService.swift",
            "Sources/Openbar/Services/Clipboard/ClipboardHistoryService.swift",
            "Sources/Openbar/Services/CommandBar/CommandBarService.swift",
            "Sources/Openbar/Services/Switcher/AppSwitcher.swift",
            "Sources/Openbar/Services/RadialMenu/RadialMenuService.swift",
            "Sources/Openbar/Services/RadialMenu/RadialNowPlayingService.swift",
            "Sources/Openbar/Services/DockPreview/DockPreviewService.swift",
            "Sources/Openbar/Services/WindowLayout/WindowLayoutService.swift",
            "Sources/Openbar/Services/DiskImageInstaller/DiskImageInstallerService.swift",
            "Sources/Openbar/Services/Finder/FinderCutPaste.swift",
            "Sources/Openbar/Services/Display/BrightnessOSD.swift",
            "Sources/Openbar/Services/CleaningMode/CleaningModeManager.swift",
            "Sources/Openbar/Services/Recorder/RecorderIndicator.swift",
        ]
        for path in surfaces {
            let source = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            suite.expect(source.range(of: #"\bOverlayPanel\(contentRect|:\s*OverlayPanel\b"#,
                                      options: .regularExpression) != nil
                         && !source.contains("NSPanel(contentRect")
                         && source.range(of: #"class \w+:\s*NSPanel\b"#, options: .regularExpression) == nil,
                         "\(path) builds its floating panels as overlays, which window managers do not list")
            suite.expect(!source.contains("styleMask.insert(.resizable)") || source.contains("canBecomeResizable = true"),
                         "\(path) says so when it makes an overlay resizable later on")
        }
    }

    /// ReplayKit, loaded by ScreenCaptureKit, may make a window it does not
    /// own resizable (#606). It only knows an overlay as an `NSWindow`.
    private static func resizing(_ suite: TestSuite) {
        func panel(_ style: NSWindow.StyleMask) -> OverlayPanel {
            OverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40),
                         styleMask: style, backing: .buffered, defer: true)
        }
        let fixed: NSWindow = panel([.borderless, .nonactivatingPanel])
        fixed.styleMask.insert(.resizable)
        suite.expect(fixed.styleMask == [.borderless, .nonactivatingPanel],
                     "a framework cannot make an overlay resizable, so its edges cannot be dragged")
        let pad: NSWindow = panel([.borderless, .nonactivatingPanel, .resizable])
        suite.expect(pad.styleMask.contains(.resizable), "an overlay made resizable is resizable")
        pad.styleMask.insert(.resizable)
        suite.expect(pad.styleMask.contains(.resizable),
                     "an overlay made resizable, as the Scratchpad and pinned screenshots are, stays so")
        let history = panel([.titled, .closable, .fullSizeContentView, .nonactivatingPanel])
        history.canBecomeResizable = true
        history.styleMask.insert(.resizable)
        suite.expect(history.styleMask.contains(.resizable), "the Clipboard History list turns resizing on")
        history.styleMask.remove(.resizable)
        suite.expect(!history.styleMask.contains(.resizable), "its cards turn resizing off again")
    }
}
