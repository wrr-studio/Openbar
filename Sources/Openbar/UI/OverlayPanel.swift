// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// A panel that floats over other apps' windows, such as the Shelf. AppKit
/// describes a non-activating panel as a system dialog, which tiling window
/// managers then track and list on whichever space is current; the borderless
/// overlays they leave alone are undescribed windows. It stays an accessible
/// window for assistive technology.
class OverlayPanel: NSPanel {
    /// For a panel that turns resizing on after it is made, as the Clipboard
    /// History list does.
    var canBecomeResizable = false
    // On the first capture ReplayKit, loaded by ScreenCaptureKit, adds
    // `.resizable` to the app's first window. That is the menu bar icon's until
    // the icon is rebuilt, then one of these (#606). A panel made resizable,
    // such as the Scratchpad or a pinned screenshot, stays so.
    override var styleMask: NSWindow.StyleMask {
        get { super.styleMask }
        set {
            let mayResize = canBecomeResizable || super.styleMask.contains(.resizable)
            super.styleMask = mayResize ? newValue : newValue.subtracting(.resizable)
        }
    }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .unknown }
}
