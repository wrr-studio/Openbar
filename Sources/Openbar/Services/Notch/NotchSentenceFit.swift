// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// A finished turn's sentence as it is drawn (#658): the figures before it,
/// what was done, and what the session wants from the person.
struct NotchSentenceWords: Hashable {
    /// Never cut: they go first when room is short.
    var facts: String? = nil
    var said: String? = nil
    var ask: String? = nil

    var isEmpty: Bool { facts == nil && said == nil && ask == nil }

    /// The whole of it, for a tooltip and for VoiceOver.
    var text: String {
        let words = [said, ask].compactMap { $0 }.joined(separator: " ")
        return [facts, words.isEmpty ? nil : words].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Cuts a sentence at a word to the lines it has (Windows and Linux:
/// sessions/fitWords.ts). A text view cuts inside a word, and always at the
/// end, where the question is: what was done gives way first.
enum NotchSentenceFit {
    /// The symbol before a question, wherever a session asks something.
    static let mark = "questionmark.bubble.fill"

    /// Where a text may end: after each word, also in languages without spaces.
    static func wordEnds(_ text: String) -> [String.Index] {
        var ends: [String.Index] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            ends.append(range.upperBound)
        }
        // "auth.ts" is one word to the eye: past any marks comes a space, the
        // end, or a letter of a script that writes without spaces.
        return ends.filter { end in
            guard let next = text[end...].first(where: { !$0.isPunctuation && !$0.isSymbol }) else { return true }
            return next.isWhitespace || next.unicodeScalars.first.map(unspaced) == true
        }
    }

    /// Han, kana and Thai, which are written without spaces between words.
    private static func unspaced(_ letter: Unicode.Scalar) -> Bool {
        switch letter.value {
        case 0x0E00...0x0E7F, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: return true
        default: return false
        }
    }

    /// The longest start of `text`, cut after a word, for which `fits` holds;
    /// nil when not even one word does.
    private static func longest(_ text: String, _ fits: (String) -> Bool) -> String? {
        let ends = wordEnds(text)
        var low = 0, high = ends.count - 1
        while low < high {
            let middle = (low + high) / 2
            if fits(String(text[..<ends[middle]]) + "…") { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? String(text[..<ends[low - 1]]) + "…" : nil
    }

    /// The words that fit: whole, else without the figures, else what was
    /// done cut, else the question cut.
    static func fit(_ words: NotchSentenceWords, _ fits: (NotchSentenceWords) -> Bool) -> NotchSentenceWords {
        if fits(words) { return words }
        let bare = NotchSentenceWords(said: words.said, ask: words.ask)
        if words.facts != nil, words.ask != nil, fits(bare) { return bare }
        let facts = words.ask == nil ? words.facts : nil
        if let said = words.said,
           let cut = longest(said, { fits(NotchSentenceWords(facts: facts, said: $0, ask: words.ask)) }),
           // Figures that would leave less than half of the sentence go before it does.
           facts == nil || cut.count * 2 >= said.count {
            return NotchSentenceWords(facts: facts, said: cut, ask: words.ask)
        }
        if facts != nil, let said = words.said {
            let alone = NotchSentenceWords(said: said)
            if fits(alone) { return alone }
            if let cut = longest(said, { fits(NotchSentenceWords(said: $0)) }) { return NotchSentenceWords(said: cut) }
        }
        guard let ask = words.ask else { return bare }
        if fits(NotchSentenceWords(ask: ask)) { return NotchSentenceWords(ask: ask) }
        return NotchSentenceWords(ask: longest(ask) { fits(NotchSentenceWords(ask: $0)) } ?? ask)
    }

    // MARK: Measuring

    /// The words cut to `lines` lines of `width`, in the system font at `size`.
    static func fit(_ words: NotchSentenceWords, lines: Int, width: CGFloat, size: CGFloat) -> NotchSentenceWords {
        fit(words) { lineCount($0, width: width, size: size) <= lines }
    }

    static func lineCount(_ words: NotchSentenceWords, width: CGFloat, size: CGFloat) -> Int {
        guard !words.isEmpty else { return 0 }
        let box = drawn(words, size: size).boundingRect(
            // SwiftUI can break a line a little before AppKit does.
            with: CGSize(width: max(1, width - 1), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
        return max(1, Int((box.height / line(size)).rounded()))
    }

    /// How wide the words are on one line.
    static func width(_ words: NotchSentenceWords, size: CGFloat) -> CGFloat {
        words.isEmpty ? 0 : ceil(drawn(words, size: size).size().width) + 2
    }

    /// A line of any script counts as high as the next.
    private static func line(_ size: CGFloat) -> CGFloat { ceil(size * 1.4) }

    private static func drawn(_ words: NotchSentenceWords, size: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = line(size)
        paragraph.maximumLineHeight = line(size)
        func piece(_ text: String, _ weight: NSFont.Weight) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                          .paragraphStyle: paragraph])
        }
        let whole = NSMutableAttributedString()
        if let facts = words.facts { whole.append(piece((words.said ?? words.ask) == nil ? facts : facts + " · ", .regular)) }
        if let said = words.said { whole.append(piece(words.ask == nil ? said : said + " ", .regular)) }
        // An em space and a space are as wide as the question's symbol.
        if let ask = words.ask { whole.append(piece("\u{2003} " + ask, .semibold)) }
        return whole
    }
}

/// The sentence under a finished turn's notice (#658): up to two lines below
/// the strip's own, at the sizes the Windows island gives it (Closed.tsx).
enum NotchNoticeSentence {
    static let size: CGFloat = 11
    static let line: CGFloat = 15
    static let lines = 2
    static let widest: CGFloat = 420
    static let padInline: CGFloat = 24
    static let padBottom: CGFloat = 10

    /// The notice's width: at least the strip's own, and as wide as the
    /// sentence asks up to `widest`, inside `limit`.
    static func width(_ words: NotchSentenceWords, strip: CGFloat, limit: CGFloat) -> CGFloat {
        let wide = min(max(strip, widest), max(strip, limit))
        return ceil(min(wide, max(strip, NotchSentenceFit.width(words, size: size) + padInline * 2)))
    }

    /// What the sentence adds to the strip's height in a notice `width` wide.
    static func height(_ words: NotchSentenceWords, width: CGFloat) -> CGFloat {
        text(words, width: width) + padBottom
    }

    /// The sentence's own lines.
    static func text(_ words: NotchSentenceWords, width: CGFloat) -> CGFloat {
        CGFloat(min(lines, NotchSentenceFit.lineCount(words, width: width - padInline * 2, size: size))) * line
    }
}
