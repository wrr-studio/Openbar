// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// One group of a Settings page that has many (#615): a card that folds into
/// its header, with a line that says how the group stands. A switch or a
/// status can sit in the header and works while the card is folded. A search
/// result or a link that asks for the group, or for a section inside it,
/// opens it, and the page's section focus scrolls to it.
struct SettingsFoldingCard<Control: View, Content: View>: View {
    private let symbol: String
    private let title: String
    private let state: String?
    private let warns: Bool
    private let foldedOnly: Bool
    private let anchor: SettingsSectionAnchor
    private let inner: Set<SettingsSectionAnchor>
    private let control: Control
    private let content: () -> Content

    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var router = SettingsRouter.shared
    @State private var open: Bool

    /// `state` is the line under the title; `warns` colors it, and with
    /// `foldedOnly` it goes once the card is open, whose rows say it then.
    /// `inner` are the sections inside that a search result can ask for.
    init(symbol: String, title: String, state: String? = nil, warns: Bool = false, foldedOnly: Bool = false,
         anchor: SettingsSectionAnchor, inner: Set<SettingsSectionAnchor> = [], startsOpen: Bool = false,
         @ViewBuilder control: () -> Control, @ViewBuilder content: @escaping () -> Content) {
        self.symbol = symbol
        self.title = title
        self.state = state
        self.warns = warns
        self.foldedOnly = foldedOnly
        self.anchor = anchor
        self.inner = inner
        self.control = control()
        self.content = content
        _open = State(initialValue: startsOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            header
            // Built only while open, so a folded group costs nothing and
            // what it checks when it appears waits until somebody looks.
            if open {
                VStack(alignment: .leading, spacing: 13) { content() }
                    .transition(.opacity)
            }
        }
        .modifier(SettingsStackedCard())
        .settingsSectionAnchor(anchor, cornerRadius: SettingsStackedCard.cornerRadius)
        .onAppear { if isAsked { open = true } }
        .onChange(of: router.requestID) { _, _ in
            if isAsked, !open { withAnimation(PanelMotion.disclosure) { open = true } }
        }
    }

    private var isAsked: Bool {
        guard let asked = router.destination.sectionAnchor else { return false }
        return asked == anchor || inner.contains(asked)
    }

    private var line: String? { open && foldedOnly ? nil : state }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                SettingsRow(symbol: symbol, title: title, caption: line, captionTint: warns ? .orange : nil) { EmptyView() }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([title, line].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(open ? l10n.s.disclosureExpanded : l10n.s.disclosureCollapsed)
            control
            // The same button once more, for the pointer alone.
            Button(action: toggle) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 16, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
    }

    private func toggle() {
        withAnimation(PanelMotion.disclosure) { open.toggle() }
    }
}

extension SettingsFoldingCard where Control == EmptyView {
    init(symbol: String, title: String, state: String? = nil, warns: Bool = false, foldedOnly: Bool = false,
         anchor: SettingsSectionAnchor, inner: Set<SettingsSectionAnchor> = [], startsOpen: Bool = false,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(symbol: symbol, title: title, state: state, warns: warns, foldedOnly: foldedOnly,
                  anchor: anchor, inner: inner, startsOpen: startsOpen, control: { EmptyView() }, content: content)
    }
}

/// The look of the cards on a page that stacks many: tighter than
/// `SettingsCard`, so a page of folded groups fits a few screens.
struct SettingsStackedCard: ViewModifier {
    static let cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.quaternary.opacity(0.35),
                        in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
    }
}

/// An option inside a folding card, lined up under the card's title: its own
/// title, the control on the right, or under the title where both don't fit,
/// and a line of explanation below.
struct SettingsSubRow<Accessory: View>: View {
    private let title: String
    private let caption: String?
    private let accessory: Accessory

    init(_ title: String, caption: String? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.caption = caption
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(title)
                    Spacer(minLength: 12)
                    accessory
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).fixedSize(horizontal: false, vertical: true)
                    accessory
                }
            }
            if let caption { SettingsSubCaption(caption) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, settingsRowTextInset)
    }
}

/// A few choices inside a folding card: segments beside the title while they
/// fit on one line, under it otherwise, and a menu there when the segments
/// don't fit either, as `SettingsChoiceRow` has them.
struct SettingsSubChoice<Value: Hashable, Options: View>: View {
    private let title: String
    private let caption: String?
    @Binding private var selection: Value
    private let options: Options

    init(_ title: String, caption: String? = nil, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        self.caption = caption
        _selection = selection
        self.options = options()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(title)
                    Spacer(minLength: 12)
                    picker.pickerStyle(.segmented).fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        picker.pickerStyle(.segmented).fixedSize()
                        picker.pickerStyle(.menu).fixedSize()
                    }
                }
            }
            if let caption { SettingsSubCaption(caption) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, settingsRowTextInset)
    }

    private var picker: some View {
        Picker(title, selection: $selection) { options }.labelsHidden()
    }
}

/// A switch inside a folding card. Its title wraps beside the switch, which
/// always keeps the right edge.
struct SettingsSubSwitch: View {
    let title: String
    var caption: String?
    @Binding var isOn: Bool

    init(_ title: String, caption: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.caption = caption
        _isOn = isOn
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                if let caption { SettingsSubCaption(caption) }
            }
            Spacer(minLength: 12)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
        }
        .padding(.leading, settingsRowTextInset)
    }
}

/// A line of explanation inside a folding card.
struct SettingsSubCaption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// How something stands, in a word beside a dot: Connected, Off, or waiting
/// on the person.
struct SettingsStatus: View {
    enum Tone { case on, waiting, off }

    let text: String
    let tone: Tone

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch tone {
        case .on: return .green
        case .waiting: return .orange
        case .off: return .secondary
        }
    }
}
