// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation

/// The island can stand on the left or right edge of a display. Closed, it
/// stands upright and stacks what it shows down its middle, as on Windows and
/// Linux (windows/src/island/geometry.ts): never too thin for a figure at the
/// display's scale, never closer to its outline than `across`, clear of a
/// notch's shoulders and rounded corners, and as long as Shape fit's width.
enum NotchSideLayoutTests {
    static func run(_ suite: TestSuite) {
        preferenceContracts(suite)
        thicknessContracts(suite)
        placementContracts(suite)
        frameContracts(suite)
        pickerContracts(suite)
        lengthContracts(suite)
        readingContracts(suite)
        noticeContracts(suite)
        quickAccessContracts(suite)
    }

    private static let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private static let visible = CGRect(x: 0, y: 70, width: 1512, height: 880)

    static func geometry(_ edge: NotchEdge, silhouette: NotchSilhouette = .notch, scale: CGFloat = 2,
                         offset: CGFloat = 0.5, shapeFit: NotchShapeFit = .standard,
                         capsuleFit: NotchCapsuleFit = .zero) -> NotchGeometry {
        NotchGeometry.side(edge, screen: screen, visibleFrame: visible, scale: scale, offset: offset,
                           silhouette: silhouette, capsuleFit: capsuleFit, shapeFit: shapeFit)
    }

    private static func preferenceContracts(_ suite: TestSuite) {
        suite.run("Side edge preferences default to the top, the middle and moving figures") {
            let defaults = UserDefaults(suiteName: "com.openbar.tests.side-edge-\(UUID().uuidString)")!
            suite.expect(NotchEdge.current(in: defaults) == .top, "a new install keeps the island at the top")
            suite.expect(NotchEdge.sideOffset(in: defaults) == 0.5, "a side island starts in the middle")
            suite.expect(NotchSideFigures.current(in: defaults) == .moving, "figures move by default")
            suite.expect(NotchSideNoticeStyle.current(in: defaults) == .compact, "a side notice is a slim column by default")
            defaults.set("bottom", forKey: DefaultsKey.notchEdge)
            defaults.set("dancing", forKey: DefaultsKey.notchSideFigures)
            defaults.set("banner", forKey: DefaultsKey.notchSideNotices)
            defaults.set(7.0, forKey: DefaultsKey.notchSideOffset)
            suite.expect(NotchEdge.current(in: defaults) == .top, "an edge not offered reads as the top")
            suite.expect(NotchSideFigures.current(in: defaults) == .moving, "an unknown figure mode reads as moving")
            suite.expect(NotchSideNoticeStyle.current(in: defaults) == .compact, "an unknown notice style reads as compact")
            defaults.set("card", forKey: DefaultsKey.notchSideNotices)
            suite.expect(NotchSideNoticeStyle.current(in: defaults) == .card, "the card can still be chosen")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.notchSideNotices] as? String == "compact",
                         "the notice style is registered as compact")
            suite.expect(NotchEdge.sideOffset(in: defaults) == 1, "an offset past the end is kept at the end")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.notchEdge] as? String == "top",
                         "the edge is registered at the top")
            for language in AppLanguage.allCases {
                let words = FeatureStrings.notchSide(language)
                suite.expect(![words.notices, words.noticesHint, words.compact, words.card].contains(where: \.isEmpty)
                             && words.compact != words.card,
                             "\(language) names the side notices' choices")
            }
            let exported = Set(SettingsBackupSupport.exportKeys())
            for key in [DefaultsKey.notchEdge, DefaultsKey.notchSideOffset, DefaultsKey.notchSideFigures,
                        DefaultsKey.notchSideNotices] {
                suite.expect(exported.contains(key), "\(key) is part of a settings backup")
            }
            suite.expect(NotchEdge.left.local(CGSize(width: 40, height: 120)) == CGSize(width: 120, height: 40)
                         && NotchEdge.top.local(CGSize(width: 40, height: 120)) == CGSize(width: 40, height: 120),
                         "a side edge sees an upright strip as long along it and thin away from it")
        }
    }

    private static func thicknessContracts(_ suite: TestSuite) {
        suite.run("A side strip is never thinner than a figure with even room needs, at any scale") {
            for scale in [1.0, 1.25, 1.5, 1.75, 2, 2.5, 3] as [CGFloat] {
                let least = NotchSideLayout.thickness(base: 0, scale: scale)
                let pixel = NotchSideLayout.figurePixel(scale: scale) / scale
                suite.expect(least >= NotchSideLayout.figureColumns * pixel + NotchSideLayout.across * 2,
                             "room for a figure at \(scale)x")
                suite.expect(least <= NotchSideLayout.maxThickness, "at most 64 at \(scale)x")
                suite.expect(NotchSideLayout.thickness(base: 60, scale: scale) == max(least, 60),
                             "Shape fit only ever thickens it at \(scale)x")
                suite.expect(NotchSideLayout.thickness(base: 200, scale: scale) == NotchSideLayout.maxThickness,
                             "and never past 64 at \(scale)x")
            }
            let thin = geometry(.left, scale: 1.25, shapeFit: NotchShapeFit(height: 20))
            suite.expect(thin.stripHeight == NotchSideLayout.thickness(base: 20, scale: 1.25),
                         "a 20-point notch is thickened on a side edge")
            let capsule = geometry(.right, silhouette: .capsule, scale: 2)
            let gap = capsule.floatingGap ?? -1
            suite.expect(gap >= 0 && capsule.stripHeight - gap * 2 >= NotchSideLayout.thickness(base: 0, scale: 2),
                         "a capsule's body is thickened, its float kept")
            suite.expect(!geometry(.left).isNotched, "a side edge has no camera to wrap")
        }
    }

    private static func placementContracts(_ suite: TestSuite) {
        suite.run("A side island is flush with its edge and stands where it was dragged") {
            let strip = CGSize(width: 140, height: 44) // along × away
            let left = geometry(.left).frame(for: strip)
            let right = geometry(.right).frame(for: strip)
            suite.expect(left.minX == screen.minX && left.width == 44 && left.height == 140, "flush with the left edge, upright")
            suite.expect(right.maxX == screen.maxX && right.width == 44, "flush with the right edge")
            let top = geometry(.left, offset: 0).frame(for: strip)
            let bottom = geometry(.left, offset: 1).frame(for: strip)
            let resting = geometry(.left).restingSize(showsContent: false).width
            suite.expect(abs(top.midY - (visible.maxY - resting / 2)) < 0.5, "at 0 it stands at the top of its room")
            suite.expect(abs(bottom.midY - (visible.minY + resting / 2)) < 0.5, "at 1 at the bottom, above the Dock")
            let open = geometry(.right).frame(for: CGSize(width: 480, height: 400))
            suite.expect(abs(open.midY - right.midY) < 0.5 && open.width == 400 && open.maxX == screen.maxX,
                         "a page opens out of the edge, centred on the strip")
            let g = geometry(.right)
            suite.expect(g.contains(CGPoint(x: screen.maxX - 1, y: right.midY), in: strip)
                         && !g.contains(CGPoint(x: screen.maxX - 60, y: right.midY), in: strip),
                         "the pointer finds the strip at the edge, not beside it")
            suite.expect(g.safeContentTop == NotchLayout.bottomInset && g.laysOutAsCapsule,
                         "a page on a side edge keeps even margins, with no camera to clear")
        }
    }

    private static func frameContracts(_ suite: TestSuite) {
        suite.run("What a side strip shows keeps its room from shoulders and rounded corners") {
            for silhouette in [NotchSilhouette.notch, .capsule] {
                for shoulder in [0.0, 100, 300] {
                    for roundness in [0.0, 100, 200] {
                        let g = geometry(.right, silhouette: silhouette,
                                         shapeFit: NotchShapeFit(height: 64, roundness: roundness, shoulderWidth: shoulder))
                        let frame = NotchSideLayout.frame(length: 300, depth: g.stripHeight, geometry: g, scale: 2)
                        let label = "\(silhouette) shoulders \(shoulder) roundness \(roundness)"
                        suite.expect(frame.inner == frame.body.thickness - NotchSideLayout.across * 2, "\(label): even room across")
                        suite.expect(frame.end >= frame.body.ends + NotchSideLayout.across, "\(label): past the shoulders")
                        let r = max(0, frame.body.farRadius - NotchSideLayout.across)
                        let along = frame.end - frame.body.ends - NotchSideLayout.across
                        let across = frame.inner / 2 - (frame.body.thickness / 2 - NotchSideLayout.across - r)
                        if r > 0 && across > 0 {
                            let distance = (pow(max(0, r - along), 2) + pow(across, 2)).squareRoot()
                            suite.expect(distance <= r + 0.01, "\(label): clear of the rounded corner")
                        }
                        let devicePixels = frame.pixel * 2
                        suite.expect(abs(devicePixels - devicePixels.rounded()) < 0.001
                                     && frame.pixel * NotchSideLayout.figureColumns <= frame.inner + 0.001,
                                     "\(label): figures in whole device pixels, inside the room")
                    }
                }
            }
        }
    }

    private static func pickerContracts(_ suite: TestSuite) {
        suite.run("The side chooser reads whole names and keeps every choice well inside its outline") {
            suite.expect(NotchSideLayout.endRoom(inset: 40, radius: 28, margin: 12) == 12,
                         "a box past the corner keeps only the margin")
            suite.expect(NotchSideLayout.endRoom(inset: 4, radius: 28, margin: 12) == 28,
                         "a box closer to the side than the margin waits out the whole corner")
            let names = [["Sessions", "Now Playing"], ["Timer", "Sitzungen", "Aktuelle Wiedergabe"],
                         ["Сеансы", "Сейчас играет", "Календарь", "ИИ-агенты"]]
            let margin = NotchSidePickerLayout.cornerMargin
            for silhouette in [NotchSilhouette.notch, .capsule] {
                for scale in [1.0, 2.0] as [CGFloat] {
                    for shoulder in [0.0, 100, 300] {
                        for roundness in [0.0, 100, 200] {
                            for height in [20.0, 64] {
                                let g = geometry(.right, silhouette: silhouette, scale: scale,
                                                 shapeFit: NotchShapeFit(height: height, roundness: roundness, shoulderWidth: shoulder))
                                for titles in names {
                                    let strip = NotchSideLayout.stackSize([30, 30, 30], geometry: g)
                                    let layout = NotchSidePickerLayout.layout(strip: strip, titles: titles, geometry: g)
                                    let label = "\(silhouette) @\(scale) h\(height) shoulders \(shoulder) roundness \(roundness) \(titles)"
                                    let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: NotchSidePickerLayout.font]).width }.max() ?? 0
                                    suite.expect(layout.choiceWidth - NotchSidePickerLayout.rowInset * 2 - NotchSidePickerLayout.symbolBox
                                                 - NotchSidePickerLayout.symbolGap >= widest, "\(label): the longest name fits whole")
                                    // Drawn as at the top: along is x, away from the edge is y.
                                    let length = layout.size.height, depth = layout.size.width
                                    let path = NotchShape(attached: true, radius: g.shapeFit.radius(height: depth),
                                                          floatingGap: g.floatingGap, shapeFit: g.shapeFit)
                                        .path(in: CGRect(x: 0, y: 0, width: length, height: depth)).cgPath
                                    let start = (length - layout.menuLength) / 2
                                    var inside = true
                                    for row in 0..<titles.count {
                                        let x0 = start + CGFloat(row) * (NotchSidePickerLayout.choiceHeight + NotchSidePickerLayout.choiceGap)
                                        let box = CGRect(x: x0, y: layout.choicesFromEdge,
                                                         width: NotchSidePickerLayout.choiceHeight, height: layout.choiceWidth)
                                        for corner in [CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)] {
                                            for degrees in stride(from: 0.0, through: 360, by: 15) {
                                                let a = degrees * .pi / 180
                                                let point = CGPoint(x: corner.x + margin * cos(a), y: corner.y + margin * sin(a))
                                                if !path.contains(point) { inside = false }
                                            }
                                        }
                                    }
                                    suite.expect(inside, "\(label): every choice keeps \(margin) pt from the outline")
                                    let frame = NotchSideLayout.frame(length: strip.height, depth: strip.width, geometry: g, scale: scale)
                                    suite.expect(length >= strip.height && depth >= strip.width + layout.choiceWidth + NotchSidePickerLayout.farPad,
                                                 "\(label): the strip and the choices both fit")
                                    suite.expect(frame.inner > 0, "\(label): the strip keeps room for what it shows")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private static func lengthContracts(_ suite: TestSuite) {
        suite.run("Shape fit's width sets a side strip's length; content never cut short") {
            var last: CGFloat = 0
            for width in [100.0, 135, 235, 400] {
                let g = geometry(.left, shapeFit: NotchShapeFit(width: width))
                let size = NotchSideLayout.stripSize(content: 60, geometry: g)
                suite.expect(size.height >= width && size.height > last, "width \(width) lengthens the strip")
                suite.expect(size.width == g.stripHeight, "as thick as the strip")
                last = size.height
            }
            let short = geometry(.left, shapeFit: NotchShapeFit(width: 100))
            suite.expect(NotchSideLayout.stripSize(content: 500, geometry: short).height > 500, "long content lengthens it")
            let narrow = NotchSideLayout.stripSize(content: 10, geometry: geometry(.left, silhouette: .capsule,
                                                                                   capsuleFit: NotchCapsuleFit(width: -40, height: 0, drop: 0)))
            let wide = NotchSideLayout.stripSize(content: 10, geometry: geometry(.left, silhouette: .capsule,
                                                                                 capsuleFit: NotchCapsuleFit(width: 40, height: 0, drop: 0)))
            suite.expect(wide.height > narrow.height, "Capsule fit's width does the same")
        }
    }

    private static func readingContracts(_ suite: TestSuite) {
        suite.run("A side reading stands in lines and shrinks to fit across") {
            suite.expect(NotchSideLayout.readingLength("12:34", size: 12) == 2 * (12 * NotchSideLayout.line).rounded(.up),
                         "two lines for minutes and seconds")
            suite.expect(NotchSideLayout.readingLength("1:02:03", size: 12) > NotchSideLayout.readingLength("12:34", size: 12),
                         "an hour adds a line")
            suite.expect(NotchSideLayout.fittedSize("12.4k", size: 13, width: 20) < 13, "a long word shrinks")
            suite.expect(NotchSideLayout.fittedSize("12", size: 13, width: 40) == 13, "a short one keeps its size")
            suite.expect(NotchSideLayout.fittedSize("100000000", size: 13, width: 4) == 8, "never below 8")
        }
    }

    private static func noticeContracts(_ suite: TestSuite) {
        suite.run("A notice on a side edge is a card whose text wraps onto two lines at most") {
            let g = geometry(.right)
            let short = NotchSideNotice.layout(title: "Copied", detail: "", mark: CGSize(width: 18, height: 18), level: false, geometry: g)
            suite.expect(short.titleLines == 1 && short.detailLines == 0, "a short title takes one line")
            suite.expect(short.size.width >= NotchSideNotice.minWidth, "a card is never narrower than its least")
            let long = NotchSideNotice.layout(
                title: "Nothing Was the Same (Deluxe Edition) — Started From the Bottom, Extended Remix",
                detail: "Drake, The Weeknd, Lil Wayne and a few more friends on the track",
                mark: CGSize(width: NotchSideNotice.art, height: NotchSideNotice.art), level: false, geometry: g)
            suite.expect(long.titleLines == NotchSideNotice.lines && long.detailLines == NotchSideNotice.lines,
                         "long text wraps and stops at two lines")
            suite.expect(long.size.width <= NotchSideNotice.maxWidth + 0.5, "the card is at most \(NotchSideNotice.maxWidth) wide")
            let text = CGFloat(long.titleLines) * NotchSideNotice.titleLine + 2 + CGFloat(long.detailLines) * NotchSideNotice.detailLine
            suite.expect(long.size.height == NotchSideNotice.padBlock * 2 + text, "with room above and below its text")
            let level = NotchSideNotice.layout(title: "Volume", detail: "45%", mark: CGSize(width: 18, height: 18), level: true, geometry: g)
            let plain = NotchSideNotice.layout(title: "Volume", detail: "45%", mark: CGSize(width: 18, height: 18), level: false, geometry: g)
            suite.expect(level.size.height == plain.size.height + NotchSideNotice.meter, "a level keeps room for its meter")
            let capsule = NotchSideNotice.layout(title: "Copied", detail: "", mark: nil, level: false,
                                                 geometry: geometry(.right, silhouette: .capsule))
            suite.expect(capsule.size.width >= short.size.width - 28 + (geometry(.right, silhouette: .capsule).floatingGap ?? 0) * 2,
                         "a capsule's card keeps its float's room")
        }
        suite.run("A compact notice on a side edge is a slim column: one line of title, two of detail at most") {
            let g = geometry(.right)
            let column = NotchSideNotice.Column.self
            let mark = CGSize(width: column.mark, height: column.mark)
            let banner = NotchSideNotice.column(
                title: "Kacper Wiśniewski (#general, The late-night match and meme crew)",
                detail: "Hey all, I pushed the new build to the server, check whether the map takes this long for you too",
                mark: mark, level: false, geometry: g)
            suite.expect(banner.size.width == column.width, "the column is \(column.width) wide, whatever its text")
            suite.expect(banner.textWidth == column.width - column.padInline * 2, "its text keeps room on both sides")
            suite.expect(banner.titleLines == 1 && banner.detailLines == 2, "one line of sender, two of message")
            let expected = column.padBlock * 2 + mark.height + column.gap + column.titleLine + 2 + 2 * column.detailLine
            suite.expect(banner.size.height == expected, "as long as its mark and lines, with room above and below")
            suite.expect(banner.size.height < 130, "shorter than a card's long side")
            let short = NotchSideNotice.column(title: "Copied", detail: "", mark: CGSize(width: 16, height: 16),
                                               level: false, geometry: g)
            suite.expect(short.detailLines == 0 && short.size.height < banner.size.height, "a word alone keeps it short")
            let level = NotchSideNotice.column(title: "Volume", detail: "45%", mark: nil, level: true, geometry: g)
            let plain = NotchSideNotice.column(title: "Volume", detail: "45%", mark: nil, level: false, geometry: g)
            suite.expect(level.size.height == plain.size.height + column.meter, "a level keeps room for its meter")
            let capsule = geometry(.right, silhouette: .capsule)
            let floated = NotchSideNotice.column(title: "Copied", detail: "", mark: nil, level: false, geometry: capsule)
            suite.expect(floated.size.width == column.width + (capsule.floatingGap ?? 0) * 2, "a capsule's column keeps its float's room")
        }
    }

    private static func quickAccessContracts(_ suite: TestSuite) {
        suite.run("The floating buttons' layout turns onto a side edge: above, below and beyond the island") {
            let right = NotchQuickAccessTurn(edge: .right, width: 500, origin: .zero)
            let left = NotchQuickAccessTurn(edge: .left, width: 500, origin: .zero)
            // Along the edge (x) and away from it (y), as at the top.
            suite.expect(right.apply(CGPoint(x: 100, y: 30)) == CGPoint(x: 470, y: 100), "the right edge is the buttons' view's right side")
            suite.expect(left.apply(CGPoint(x: 100, y: 30)) == CGPoint(x: 30, y: 100), "the left edge is its left side")
            let rect = right.apply(CGRect(x: 10, y: 20, width: 40, height: 60))
            suite.expect(rect == CGRect(x: 420, y: 10, width: 60, height: 40), "a hover rect turns with it")
            let body = CGRect(x: 72, y: 0, width: 300, height: 400)
            let configuration = NotchQuickAccessConfiguration(side: .left, actions: [.explore])
            let placed = NotchQuickAccessLayout.placements(configuration, body: body,
                                                           headerTop: NotchQuickAccessLayout.sideHeaderTop, turn: right)
            for placement in placed {
                let centre = placement.center(progress: 1)
                switch placement.side {
                case .left: suite.expect(centre.y < body.minX, "a top-left button stands above the island")
                case .right: suite.expect(centre.y > body.maxX, "a top-right button stands below it")
                case .bottom: suite.expect(centre.x < 500 - body.maxY, "a bottom button stands beyond its far side")
                }
            }
            suite.expect(!placed.isEmpty, "the island's own button is placed")
        }
    }
}
