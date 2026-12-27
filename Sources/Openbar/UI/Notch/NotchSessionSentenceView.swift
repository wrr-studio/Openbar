// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A finished turn's sentence (#658), cut at a word to the lines it has. The
/// part that wants an answer stands apart by its weight and its symbol, not
/// by color alone.
struct NotchSentenceText: View {
    let words: NotchSentenceWords
    var lines = 1
    var size: CGFloat = 10.5
    var color: Color = .white.opacity(0.72)
    var alignment: TextAlignment = .leading
    /// The room it has, where the caller knows it before the first layout.
    var width: CGFloat? = nil
    @State private var measured: CGFloat = 0

    var body: some View {
        let room = width ?? measured
        let fitted = room > 0 ? NotchSentenceFit.fit(words, lines: lines, width: room, size: size) : words
        Self.text(fitted, size: size)
            .foregroundStyle(color)
            .lineLimit(lines)
            .truncationMode(.tail)
            .multilineTextAlignment(alignment)
            .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
            .background {
                if width == nil {
                    GeometryReader { box in
                        Color.clear.onChange(of: box.size.width, initial: true) { _, room in measured = room }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(words.text)
    }

    private static func text(_ words: NotchSentenceWords, size: CGFloat) -> Text {
        let regular = Font.system(size: size)
        var whole = Text(verbatim: "")
        if let facts = words.facts {
            whole = Text(verbatim: (words.said ?? words.ask) == nil ? facts : facts + " · ")
                .font(regular).foregroundColor(.white.opacity(0.55))
        }
        if let said = words.said { whole = whole + Text(verbatim: words.ask == nil ? said : said + " ").font(regular) }
        guard let ask = words.ask else { return whole }
        return whole
            + Text(Image(systemName: NotchSentenceFit.mark)).font(.system(size: size * 0.95, weight: .semibold))
                .foregroundColor(ClaudeSessionPhase.waitingInput.tint)
            + Text(verbatim: " " + ask).font(.system(size: size, weight: .semibold)).foregroundColor(.white)
    }
}

/// The sentence of a session in its place. A later one, as Claude Code's
/// recap minutes after the turn, fades over the first, with reduced motion
/// too: the words never move, and the place keeps its height.
struct NotchSessionSentence: View {
    let session: ClaudeSession
    let text: NotchClaudeSessionStrings
    var lines = 2
    var size: CGFloat = 12
    var color: Color = .white.opacity(0.72)
    var alignment: TextAlignment = .leading
    /// The turn in figures before a sentence worked out from the reply,
    /// where nothing else beside it has them.
    var facts = true

    var body: some View {
        let words = NotchClaudeSessionsSupport.sentenceWords(session, facts: facts, text: text)
        ZStack(alignment: alignment == .center ? .top : .topLeading) {
            if let words {
                NotchSentenceText(words: words, lines: lines, size: size, color: color, alignment: alignment)
                    .id(words)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: words)
        .help(session.sentence?.text ?? "")
    }
}

/// Brings the last "While you were away" card back (#658), while it still
/// has a session to show.
struct NotchAwayAgainButton: View {
    let text: NotchClaudeSessionStrings
    @ObservedObject private var card = NotchAwayCard.shared
    @ObservedObject private var service = ClaudeSessionService.shared

    var body: some View {
        if card.canReopen(service.sessions) {
            Button { card.reopen() } label: {
                Image(systemName: "moon.stars")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(width: 24, height: 22)
                    .padding(2)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(text.awayCard)
            .accessibilityLabel(text.awayCard)
            .transition(.opacity)
        }
    }
}
