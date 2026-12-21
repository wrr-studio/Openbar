// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The island standing on a left or right edge (NotchEdge): the closed
/// island upright, as long as what it stacks (NotchSideContent), its pages
/// as at the top but longer by the shape's ends, which they keep clear of.
extension NotchService {
    /// The closed island stands upright on a side edge; pages, notices and
    /// previews open out of it as they would at the top.
    var showsSideStrip: Bool {
        geometry.edge.isSide && !fullscreenCompact && captureControls == nil && !expanded && !dragPlaceholder
            && notice == nil && !peeking
    }

    /// The island's size on screen on a side edge, or nil at the top.
    var sideSurfaceSize: CGSize? {
        guard geometry.edge.isSide, !sideMeasuring else { return nil }
        guard showsSideStrip else {
            // A notice stands on the edge as a slim column, or as a card
            // reaching into the screen (NotchSideNoticeStyle).
            if let notice, !noticeExpanded, captureControls == nil, !expanded {
                let card = NotchSideNoticeCard.layout(notice, geometry: geometry).size
                return CGSize(width: card.width, height: card.height + geometry.sideAlongInset * 2)
            }
            // A page keeps the size it has at the top, longer along the edge
            // by the shape's ends, so what it shows clears them.
            sideMeasuring = true
            defer { sideMeasuring = false }
            var size = surfaceSize
            size.height += geometry.sideAlongInset * 2
            return size
        }
        let figures = NotchSideFigures.current()
        let resting = NotchSideContent.size(activity: compactActivity, idle: idleContent, geometry: geometry, figures: figures)
        let size = showsCompactActivityPicker
            ? NotchSidePickerLayout.layout(strip: resting,
                                           titles: NotchSidePicker.titles(compactActivities, language: L10n.shared.language),
                                           geometry: geometry).size
            : resting
        // The pointer swells the strip a little, upright as at the top.
        // The shape swells as much as what it shows (NotchSideClosedView.pulse).
        let pulse = NotchSideClosedView.pulse
        return hoverEmphasized && !showsCompactActivityPicker
            ? CGSize(width: (size.width * pulse).rounded(), height: (size.height * pulse).rounded()) : size
    }

    /// On a side edge, how far down along it the island moves from the
    /// strip's place so an open page, with the floating buttons above and
    /// below it, stays on screen; nil at the top.
    var sideSurfaceShift: CGFloat? {
        guard geometry.edge.isSide else { return nil }
        let buttons = expanded && captureControls == nil && !NotchQuickAccessConfiguration.current().buttons.isEmpty
        let length = surfaceSize.height + (buttons ? NotchQuickAccessLayout.gutter * 2 : 0)
        let area = geometry.sideArea.insetBy(dx: 0, dy: 8)
        let centre = geometry.sideCentreY
        let up: CGFloat
        if length >= area.height { up = area.midY - centre }
        else if centre + length / 2 > area.maxY { up = area.maxY - (centre + length / 2) }
        else if centre - length / 2 < area.minY { up = area.minY - (centre - length / 2) }
        else { up = 0 }
        return -up
    }

    /// Where the island stands, read with the rest of its preferences.
    static func sideGeometry(for screen: NSScreen, edge: NotchEdge) -> NotchGeometry {
        NotchGeometry.side(edge, screen: screen.frame, visibleFrame: screen.visibleFrame,
                           scale: screen.backingScaleFactor, offset: NotchEdge.sideOffset(),
                           layout: NotchSize(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.notchSize) ?? "") ?? .spacious,
                           customWidth: UserDefaults.standard.double(forKey: DefaultsKey.notchCustomWidth),
                           customHeight: UserDefaults.standard.double(forKey: DefaultsKey.notchCustomHeight),
                           silhouette: NotchSilhouette.current(), capsuleFit: NotchCapsuleFit.current(),
                           shapeFit: NotchShapeFit.current())
    }
}
