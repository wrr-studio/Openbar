// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The RSS page (#339): one list of cards from every feed, newest first.
/// A click opens the post in the browser and marks it read.
struct NotchRSSView: View {
    let size: CGSize
    @ObservedObject private var rss = NotchRSSService.shared
    @ObservedObject private var l10n = L10n.shared
    private var text: NotchRSSStrings { FeatureStrings.notchRSS(l10n.language) }

    static let cardWidth: CGFloat = 264
    static let cardHeight: CGFloat = 68

    var body: some View {
        Group {
            if rss.feeds.isEmpty {
                empty(symbol: NotchModule.rss.symbol, title: text.noFeeds, detail: text.noFeedsHint, action: true)
            } else if rss.timeline.isEmpty {
                empty(symbol: NotchModule.rss.symbol, title: rss.refreshing ? text.loading : text.noPosts,
                      detail: nil, action: false)
            } else {
                let items = rss.timeline
                let rows = NotchLayout.railRows(
                    count: items.count,
                    perRow: NotchLayout.railCapacity(width: size.width, itemWidth: Self.cardWidth, spacing: 8),
                    rowHeight: Self.cardHeight, spacing: 8, height: size.height)
                let cardHeight = min(Self.cardHeight + 18, (size.height - CGFloat(rows - 1) * 8) / CGFloat(rows))
                TimelineView(.everyMinute) { _ in
                    NotchRail(items: items, rows: rows, itemWidth: Self.cardWidth, width: size.width) { item in
                        NotchRSSCard(item: item, feed: rss.feed(item.feed), unread: !rss.read.contains(item.id), text: text)
                            .frame(height: cardHeight)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, l10n.language.formattingLocale())
    }

    private func empty(symbol: String, title: String, detail: String?, action: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light)).foregroundStyle(.white.opacity(0.6))
                .frame(width: 56, height: 56)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .festiveGlyphHat()
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if action {
                    NotchPillButton(title: text.addFeeds, prominent: true) {
                        NotchService.shared.openSettings(showing: .rss)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One post: its picture when the feed has one, the title, and the feed and how long ago.
private struct NotchRSSCard: View {
    let item: NotchRSSItem
    let feed: NotchRSSFeed?
    let unread: Bool
    let text: NotchRSSStrings
    @State private var hovering = false

    var body: some View {
        Button { NotchRSSService.shared.open(item) } label: {
            HStack(alignment: .center, spacing: 10) {
                if let image = item.image.flatMap(URL.init(string:)) {
                    AsyncImage(url: image) { phase in
                        if let picture = phase.image { picture.resizable().scaledToFill() } else { Color.white.opacity(0.06) }
                    }
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: unread ? .semibold : .regular))
                        .foregroundStyle(.white.opacity(unread ? 1 : 0.62))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 5) {
                        if unread {
                            Circle().fill(Color(nsColor: BrandPalette.accent)).frame(width: 6, height: 6)
                                .accessibilityLabel(text.unread)
                        }
                        NotchRSSFeedIcon(feed: feed, size: 12)
                        Text(feed?.displayName ?? "").lineLimit(1)
                        Text("·")
                        // A post dated ahead of this Mac's clock reads as just now, never "in 2 hr".
                        Text(min(item.date, Date()), format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                            .lineLimit(1).fixedSize()
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.white.opacity(hovering ? 0.1 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .festiveCard(cornerRadius: 14)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 14))
        .onHover { hovering = $0 }
        .help(item.link)
        .contextMenu {
            Button(text.openPost) { NotchRSSService.shared.open(item) }
            Button(text.copyLink) { NotchRSSService.shared.copyLink(item) }
            Divider()
            Button(unread ? text.markRead : text.markUnread) { NotchRSSService.shared.setRead(item.id, unread) }
        }
    }
}

struct NotchRSSFeedIcon: View {
    let feed: NotchRSSFeed?
    let size: CGFloat

    var body: some View {
        Group {
            if let url = feed?.iconURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() } else { placeholder }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Image(systemName: NotchModule.rss.symbol).resizable().scaledToFit().foregroundStyle(.orange)
    }
}

/// The page's top row: which feed it shows, and Refresh and Mark All as Read.
struct NotchRSSFilterMenu: View {
    @ObservedObject private var rss = NotchRSSService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let text = FeatureStrings.notchRSS(l10n.language)
        if rss.feeds.count > 1 {
            Menu {
                Button(text.allFeeds) { rss.filter = nil }
                Divider()
                ForEach(rss.feeds) { feed in
                    Button(feed.displayName) { rss.filter = feed.id }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(rss.filter.flatMap { rss.feed($0)?.displayName } ?? text.allFeeds).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(text.feeds)
        }
    }
}

struct NotchRSSActions: View {
    @ObservedObject private var rss = NotchRSSService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let text = FeatureStrings.notchRSS(l10n.language)
        if !rss.feeds.isEmpty { actions(text) }
    }

    private func actions(_ text: NotchRSSStrings) -> some View {
        HStack(spacing: 2) {
            if rss.refreshing {
                ProgressView().controlSize(.mini).frame(width: 28, height: 28)
            } else {
                NotchIconButton(symbol: "arrow.clockwise", title: text.refresh) { rss.refresh() }
                    .disabled(rss.feeds.isEmpty)
            }
            NotchIconButton(symbol: "checkmark.circle", title: text.markAllRead) { rss.markAllRead() }
                .disabled(!rss.timeline.contains { !rss.read.contains($0.id) })
        }
    }
}

/// Settings › Dynamic Island › RSS: the feeds, how often they are checked, and OPML.
struct NotchRSSSettingsControls: View {
    @ObservedObject private var rss = NotchRSSService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchRSSInterval) private var interval = NotchRSSInterval.default.rawValue
    @State private var draft = ""
    @State private var note: String?
    private var text: NotchRSSStrings { FeatureStrings.notchRSS(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text.feedsHint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField(text.addPlaceholder, text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                    .disabled(rss.adding)
                if rss.adding { ProgressView().controlSize(.small) }
                Button(text.add, action: add)
                    .disabled(rss.adding || draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if rss.adding {
                Text(text.adding).font(.caption).foregroundStyle(.secondary)
            } else if let problem = rss.addProblem {
                Text(describe(problem)).font(.caption).foregroundStyle(.orange)
            } else if let note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if !rss.feeds.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(rss.feeds.enumerated()), id: \.element.id) { index, feed in
                        if index > 0 { Divider() }
                        NotchRSSFeedRow(feed: feed, first: index == 0, last: index == rss.feeds.count - 1, text: text)
                    }
                }
            }
            SettingsChoiceRow(symbol: "clock.arrow.circlepath", title: text.refreshEvery,
                              selection: Binding(get: { NotchRSSInterval(rawValue: interval) ?? .default },
                                                 set: { interval = $0.rawValue })) {
                Text(text.every15).tag(NotchRSSInterval.quarter)
                Text(text.every30).tag(NotchRSSInterval.half)
                Text(text.every60).tag(NotchRSSInterval.hour)
            }
            HStack(spacing: 8) {
                Button(text.importOPML, action: importOPML)
                Button(text.exportOPML, action: exportOPML).disabled(rss.feeds.isEmpty)
            }
        }
        .onChange(of: interval) { NotchRSSService.shared.syncWithPreferences() }
    }

    private func add() {
        let typed = draft
        note = nil
        Task {
            if await rss.add(typed) { draft = "" }
        }
    }

    private func describe(_ problem: NotchRSSService.AddProblem) -> String {
        switch problem {
        case .address: return text.errorAddress
        case .duplicate: return text.errorDuplicate
        case .opml: return text.errorOPML
        case .fetch(let reason): return NotchRSSFeedRow.describe(reason, text)
        }
    }

    private func importOPML() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "opml") ?? .xml, .xml]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        rss.addProblem = nil
        if let added = rss.importOPML(data) { note = text.imported(added) } else { rss.addProblem = .opml }
    }

    private func exportOPML() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "opml") ?? .xml]
        panel.nameFieldStringValue = "Openbar RSS.opml"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? Data(rss.exportOPML().utf8).write(to: url, options: .atomic)
    }
}

private struct NotchRSSFeedRow: View {
    let feed: NotchRSSFeed
    let first: Bool
    let last: Bool
    let text: NotchRSSStrings

    static func describe(_ problem: NotchRSSProblem, _ text: NotchRSSStrings) -> String {
        switch problem {
        case .unreachable: return text.errorUnreachable
        case .status(let code): return text.status(code)
        case .notFeed: return text.errorNotFeed
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            NotchRSSFeedIcon(feed: feed, size: 16)
            VStack(alignment: .leading, spacing: 2) {
                // Shows the name in use; typing the feed's own title back clears the person's.
                TextField(text.namePlaceholder, text: Binding(
                    get: { feed.name.isEmpty ? feed.title : feed.name },
                    set: { NotchRSSService.shared.rename(feed.id, to: $0 == feed.title ? "" : $0) }))
                    .textFieldStyle(.plain)
                    .font(.body)
                Text(feed.url).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if let problem = feed.problem {
                    Label(Self.describe(problem, text), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 4)
            Button { NotchRSSService.shared.move(feed.id, by: -1) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.borderless).disabled(first).help(text.moveUp).accessibilityLabel(text.moveUp)
            Button { NotchRSSService.shared.move(feed.id, by: 1) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.borderless).disabled(last).help(text.moveDown).accessibilityLabel(text.moveDown)
            Button { NotchRSSService.shared.remove(feed.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).help(text.remove).accessibilityLabel(text.remove)
        }
        .padding(.vertical, 6)
    }
}
