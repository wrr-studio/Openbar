// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Where the island stands. The top keeps it under the camera, where it has
/// always been; a side edge stands the closed island upright against the
/// left or right edge of the display, where it can be dragged up and down,
/// and opens out of that edge. The bottom edge is not offered.
enum NotchEdge: String, CaseIterable {
    case top, left, right

    var isSide: Bool { self != .top }

    static func current(in defaults: UserDefaults = .standard) -> NotchEdge {
        NotchEdge(rawValue: defaults.string(forKey: DefaultsKey.notchEdge) ?? "") ?? .top
    }

    /// Where along a side edge the island stands, from the top (0) to the bottom (1) of the room it has.
    static func sideOffset(in defaults: UserDefaults = .standard) -> CGFloat {
        let stored = defaults.object(forKey: DefaultsKey.notchSideOffset) as? NSNumber
        let value = stored?.doubleValue ?? 0.5
        return value.isFinite ? min(1, max(0, value)) : 0.5
    }

    /// A size as seen from the edge: width along it, height away from it.
    /// The top's own sizes already are; a side edge swaps them.
    func local(_ size: CGSize) -> CGSize { isSide ? CGSize(width: size.height, height: size.width) : size }

    /// The size on screen of a shape `local` long along the edge and deep away from it.
    func screen(_ local: CGSize) -> CGSize { isSide ? CGSize(width: local.height, height: local.width) : local }
}

/// How the sessions' figures show on a side edge: moving with their phase,
/// standing still, or the agents' marks instead.
enum NotchSideFigures: String, CaseIterable {
    case moving, still, off

    static func current(in defaults: UserDefaults = .standard) -> NotchSideFigures {
        NotchSideFigures(rawValue: defaults.string(forKey: DefaultsKey.notchSideFigures) ?? "") ?? .moving
    }
}

/// How a notice shows on a side edge (windows: settings.sideNotices): a slim
/// column along the strip, its mark over a line of title and two of detail,
/// or the wider card reaching into the screen.
enum NotchSideNoticeStyle: String, CaseIterable {
    case compact, card

    static func current(in defaults: UserDefaults = .standard) -> NotchSideNoticeStyle {
        NotchSideNoticeStyle(rawValue: defaults.string(forKey: DefaultsKey.notchSideNotices) ?? "") ?? .compact
    }
}

/// The closed island standing on a side edge (Windows and Linux:
/// windows/src/island/geometry.ts, sideFrame). What it shows stacks down its
/// middle, `across` from the outline on both sides and, at its ends, clear of
/// a notch's shoulders and of rounded corners, whatever Shape fit, Capsule
/// fit or display scale asks; it is never too thin for a figure.
enum NotchSideLayout {
    /// Room kept across, between the outline and what the strip shows, on each side.
    static let across: CGFloat = 6
    /// The sprite columns a side strip is thick enough for: a figure with its arms out.
    static let figureColumns: CGFloat = 20
    /// The most a side strip may be thick, as Shape fit's height at the top.
    static let maxThickness: CGFloat = 64

    /// Device pixels per sprite pixel: whole pixels, a figure's body about 24 points wide.
    static func figurePixel(scale: CGFloat) -> CGFloat {
        let s = max(1, scale.isFinite ? scale : 1)
        return max(1, (24 * s / 17).rounded())
    }

    /// How thick a side strip's body is: `base` (the shape's own), but never
    /// too thin for a figure with even room on both sides, and at most 64.
    static func thickness(base: CGFloat, scale: CGFloat) -> CGFloat {
        let s = max(1, scale.isFinite ? scale : 1)
        let least = (figureColumns * figurePixel(scale: s) / s).rounded(.up) + across * 2
        return min(maxThickness, max(least, base.isFinite ? base.rounded() : least))
    }

    /// The body of a strip standing on a side edge, in edge terms.
    struct Body: Equatable {
        /// Across, from the screen edge: where the body starts and how thick it is.
        var start: CGFloat
        var thickness: CGFloat
        /// Along, at each end: a notch's shoulders or a capsule's.
        var ends: CGFloat
        /// Rounding of the corners away from the screen, and on its side.
        var farRadius: CGFloat
        var edgeRadius: CGFloat
    }

    /// The body of a strip `length` long and `depth` thick on `geometry`'s side edge.
    static func body(length: CGFloat, depth: CGFloat, geometry: NotchGeometry) -> Body {
        if let gap = geometry.floatingGap {
            let body = NotchLayout.capsuleBody(in: CGRect(x: 0, y: 0, width: length, height: depth), gap: gap)
            let corner = min(NotchLayout.capsuleRadius(height: body.height) * geometry.shapeFit.roundness,
                             body.height / 2, body.width / 2)
            return Body(start: body.minY, thickness: body.height, ends: body.minX, farRadius: corner, edgeRadius: corner)
        }
        let shoulder = geometry.shapeFit.shoulder(height: depth, width: length)
        let radius = min(geometry.shapeFit.radius(height: depth), depth / 2, max(0, (length - shoulder * 2) / 2))
        return Body(start: 0, thickness: depth, ends: shoulder, farRadius: radius, edgeRadius: 0)
    }

    /// How far along from the body's end a box `width` wide, centred across
    /// the body, starts to keep `across` from a corner rounded by `radius`.
    static func cornerRoom(_ body: Body, width: CGFloat, radius: CGFloat) -> CGFloat {
        let r = max(0, radius - across)
        let reach = width / 2 - (body.thickness / 2 - across - r)
        guard reach > 0, r > 0 else { return across }
        let x = min(r, reach)
        return across + r - (max(0, r * r - x * x)).squareRoot()
    }

    /// How far along from the body's end a box `inset` from one of its sides
    /// across starts, to keep `margin` inside that side's corner rounded by
    /// `radius`. A box closer than `margin` to that side waits out the whole corner.
    static func endRoom(inset: CGFloat, radius: CGFloat, margin: CGFloat) -> CGFloat {
        let r = max(0, radius)
        guard r > margin, inset < r else { return margin }
        let reach = r - margin, across = r - inset
        guard across < reach else { return r }
        return max(margin, r - (reach * reach - across * across).squareRoot())
    }

    /// How a side strip lays out what it shows.
    struct Frame: Equatable {
        var body: Body
        /// The widest thing it shows across, keeping `across` on both sides.
        var inner: CGFloat
        /// From each end of the strip to where its content starts.
        var end: CGFloat
        /// Between items along the strip.
        var gap: CGFloat
        /// The size of readings.
        var text: CGFloat
        /// Points per sprite pixel for figures, in whole device pixels.
        var pixel: CGFloat
    }

    static func frame(length: CGFloat, depth: CGFloat, geometry: NotchGeometry, scale: CGFloat) -> Frame {
        let body = body(length: length, depth: depth, geometry: geometry)
        let inner = max(0, body.thickness - across * 2)
        let s = max(1, scale.isFinite ? scale : 1)
        let devicePixels = max(1, (inner * s / figureColumns).rounded(.down))
        let round = max(cornerRoom(body, width: inner, radius: body.farRadius),
                        cornerRoom(body, width: inner, radius: body.edgeRadius))
        return Frame(body: body, inner: inner,
                     end: (body.ends + max(round, (body.thickness * 0.22).rounded())).rounded(.up),
                     gap: max(5, (body.thickness * 0.14).rounded()),
                     text: min(15, max(11, body.thickness * 0.3)).rounded(),
                     pixel: devicePixels / s)
    }

    /// The frame of a strip on `geometry`'s side edge before its length is known.
    static func frame(geometry: NotchGeometry) -> Frame {
        frame(length: 1000, depth: geometry.stripHeight, geometry: geometry, scale: geometry.scale)
    }

    /// The upright strip on screen: as thick as the strip, as long as
    /// `content` with room at both ends, and never shorter than the island
    /// at rest, so Shape fit's width (or Capsule fit's) sets its length.
    static func stripSize(content: CGFloat, geometry: NotchGeometry) -> CGSize {
        let thickness = geometry.stripHeight
        let frame = frame(geometry: geometry)
        let least = max((thickness * 1.4).rounded(), geometry.restingSize(showsContent: false).width.rounded())
        return CGSize(width: thickness, height: max(least, (content + frame.end * 2).rounded(.up)))
    }

    /// The length of items stacked with the frame's gap between them.
    static func stackLength(_ lengths: [CGFloat], gap: CGFloat) -> CGFloat {
        lengths.reduce(0, +) + CGFloat(max(0, lengths.count - 1)) * gap
    }

    /// The upright strip for these items.
    static func stackSize(_ lengths: [CGFloat], geometry: NotchGeometry) -> CGSize {
        stripSize(content: stackLength(lengths, gap: frame(geometry: geometry).gap), geometry: geometry)
    }

    /// A reading's line height as a share of its size: the glyphs' own, so lines never overlap.
    static let line: CGFloat = 1.25
    /// The length of a reading split into lines at its colons.
    static func readingLength(_ text: String, size: CGFloat) -> CGFloat {
        CGFloat(max(1, text.split(separator: ":", omittingEmptySubsequences: false).count)) * (size * line).rounded(.up)
    }
    /// The size a reading's longest line takes to fit `width` across: `size` at most, 8 at least.
    static func fittedSize(_ text: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let longest = max(1, text.split(separator: ":", omittingEmptySubsequences: false).map(\.count).max() ?? 1)
        return max(8, min(size, (width / (CGFloat(longest) * 0.64)).rounded(.down)))
    }
}

/// Two or more activities on a side edge with the pointer on the island: the
/// strip stays against the edge where it stood and the choices stand beside
/// it, toward the screen (windows: sidePickerLayout). The choices are as wide
/// as the longest name needs and kept clear of the outline: `farPad` from its
/// far side and, along, past the shape's ends and its rounded corners.
enum NotchSidePickerLayout {
    static let choiceHeight: CGFloat = 32
    static let choiceGap: CGFloat = 6
    /// Between the strip and the choices.
    static let spacing: CGFloat = 8
    /// From the choices to the outline: its far side and, along, its ends,
    /// so they never look cut off.
    static let farPad: CGFloat = 14
    /// The least room kept from a rounded corner's curve.
    static let cornerMargin: CGFloat = 12
    /// Inside a choice: the name's room from its ends, the symbol's box and gap.
    static let rowInset: CGFloat = 10
    static let symbolBox: CGFloat = 16
    static let symbolGap: CGFloat = 7
    static let minChoiceWidth: CGFloat = 116
    static let maxChoiceWidth: CGFloat = 220
    static let font = NSFont.systemFont(ofSize: 12, weight: .medium)

    struct Layout: Equatable {
        /// The island on screen: across the edge, along it.
        var size: CGSize
        var choiceWidth: CGFloat
        /// From the screen edge to the choices' near side.
        var choicesFromEdge: CGFloat
        var menuLength: CGFloat
    }

    /// A choice wide enough for the longest of `titles`, within bounds.
    static func choiceWidth(_ titles: [String]) -> CGFloat {
        let text = titles.map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) + 1 }.max() ?? 0
        return min(maxChoiceWidth, max(minChoiceWidth, (rowInset * 2 + symbolBox + symbolGap + text).rounded(.up)))
    }

    static func layout(strip: CGSize, titles: [String], geometry: NotchGeometry) -> Layout {
        let choice = choiceWidth(titles)
        let count = CGFloat(max(1, titles.count))
        let menu = count * choiceHeight + (count - 1) * choiceGap
        let depth = (strip.width + spacing + choice + farPad + (geometry.floatingGap ?? 0)).rounded(.up)
        let margin = NotchSideLayout.across
        // The body at this depth; its ends and corners stay the same at any
        // length past both rounded ends.
        let body = NotchSideLayout.body(length: max(1000, strip.height), depth: depth, geometry: geometry)
        let far = body.start + body.thickness
        let menuRoom = body.ends + max(farPad, NotchSideLayout.endRoom(inset: far - (strip.width + spacing + choice),
                                                                       radius: body.farRadius, margin: cornerMargin))
        // What the strip shows keeps its own room from its ends (frame.end);
        // the wider shape's corner by the edge may ask for more.
        let frame = NotchSideLayout.frame(length: strip.height, depth: strip.width, geometry: geometry, scale: geometry.scale)
        let near = (strip.width - frame.inner) / 2
        let stripRoom = body.ends + NotchSideLayout.endRoom(inset: near - body.start, radius: body.edgeRadius, margin: margin)
        let length = max(strip.height + 2 * max(0, stripRoom - frame.end), menu + 2 * menuRoom).rounded(.up)
        return Layout(size: CGSize(width: depth, height: length), choiceWidth: choice,
                      choicesFromEdge: strip.width + spacing, menuLength: menu)
    }
}

/// A notice on a left or right edge (windows: NoticeTile): a small card, its
/// mark beside a title and a detail that wrap onto a second line, instead of
/// one long line pushed out of the edge with no room above or below it.
enum NotchSideNotice {
    static let padBlock: CGFloat = 14
    static let padInline: CGFloat = 16
    static let gap: CGFloat = 10
    static let minWidth: CGFloat = 132
    static let maxWidth: CGFloat = 240
    static let art: CGFloat = 36
    static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let titleLine: CGFloat = 16
    static let detailFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    static let detailLine: CGFloat = 15
    static let lines = 2
    /// Lines of a finished turn's sentence under the detail (#658).
    static let sentenceLines = 3
    /// Room for a level's meter under the text.
    static let meter: CGFloat = 11

    struct Layout: Equatable {
        /// The card on screen, without the shape's ends along the edge.
        var size: CGSize
        var textWidth: CGFloat
        var titleLines: Int
        var detailLines: Int
        var sentenceLines = 0
    }

    /// How many lines `text` takes at `width`, at most `limit`.
    static func lineCount(_ text: String, font: NSFont, width: CGFloat, line: CGFloat, limit: Int = lines) -> Int {
        guard !text.isEmpty else { return 0 }
        let box = (text as NSString).boundingRect(with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude),
                                                  options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                  attributes: [.font: font])
        return min(limit, max(1, Int((box.height / max(1, font.ascender - font.descender + font.leading)).rounded())))
    }

    /// The card for a notice with this text and a mark of `mark` size (nil for none).
    static func layout(title: String, detail: String, mark: CGSize?, level: Bool, geometry: NotchGeometry,
                       sentence: NotchSentenceWords? = nil) -> Layout {
        let floatGap = geometry.floatingGap ?? 0
        let chrome = padInline * 2 + floatGap * 2 + (mark.map { $0.width + gap } ?? 0)
        let room = max(60, min(maxWidth, geometry.screen.width / 3) - chrome)
        func natural(_ text: String, _ font: NSFont) -> CGFloat {
            text.isEmpty ? 0 : ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1
        }
        let spoken = sentence.map { NotchSentenceFit.width($0, size: NotchNoticeSentence.size) } ?? 0
        let textWidth = ceil(min(room, max(natural(title, titleFont), natural(detail, detailFont), spoken, minWidth - chrome)))
        let sentenceLines = sentence.map {
            min(self.sentenceLines, NotchSentenceFit.lineCount($0, width: textWidth, size: NotchNoticeSentence.size))
        } ?? 0
        let titleLines = lineCount(title, font: titleFont, width: textWidth, line: titleLine)
        let detailLines = lineCount(detail, font: detailFont, width: textWidth, line: detailLine)
        let text = CGFloat(titleLines) * titleLine + (detailLines > 0 ? 2 + CGFloat(detailLines) * detailLine : 0)
            + (sentenceLines > 0 ? 2 + CGFloat(sentenceLines) * detailLine : 0) + (level ? meter : 0)
        return Layout(size: CGSize(width: chrome + textWidth, height: padBlock * 2 + max(text, mark?.height ?? 0)),
                      textWidth: textWidth, titleLines: titleLines, detailLines: detailLines, sentenceLines: sentenceLines)
    }

    /// The compact notice (NotchSideNoticeStyle.compact; windows: NoticeColumn):
    /// a slim column hardly wider than the strip, its mark over one line of
    /// title and two lines of detail at most, all centred.
    enum Column {
        static let width: CGFloat = 64
        static let padBlock: CGFloat = 12
        static let padInline: CGFloat = 6
        static let gap: CGFloat = 5
        static let mark: CGFloat = 20
        static let art: CGFloat = 28
        static let titleFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
        static let titleLine: CGFloat = 12
        static let detailFont = NSFont.systemFont(ofSize: 9, weight: .medium)
        static let detailLine: CGFloat = 11
        static let meter: CGFloat = 9
    }

    /// The column for a notice with this text and a mark of `mark` size (nil for none).
    static func column(title: String, detail: String, mark: CGSize?, level: Bool, geometry: NotchGeometry) -> Layout {
        let floatGap = geometry.floatingGap ?? 0
        let textWidth = Column.width - Column.padInline * 2
        let titleLines = title.isEmpty ? 0 : 1
        let detailLines = lineCount(detail, font: Column.detailFont, width: textWidth, line: Column.detailLine)
        let height = Column.padBlock * 2 + (mark.map { $0.height + Column.gap } ?? 0)
            + CGFloat(titleLines) * Column.titleLine
            + (detailLines > 0 ? 2 + CGFloat(detailLines) * Column.detailLine : 0)
            + (level ? Column.meter : 0)
        return Layout(size: CGSize(width: Column.width + floatGap * 2, height: height),
                      textWidth: textWidth, titleLines: titleLines, detailLines: detailLines)
    }
}
