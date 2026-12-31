// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import CoreImage.CIFilterBuiltins
import SwiftUI

/// Settings › Phone, notifications away from the computer (#214, #615): what
/// leaves the Mac, when messages go out, then a card per channel with its
/// state: the two bots (Telegram, with a token from BotFather and the one-time
/// code that links the phone, and Discord's the same way, #497) and a Discord
/// webhook set up before. The same cards as PhoneSettings.tsx on Windows and
/// Linux.
struct PhoneApprovalsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsPhoneAwayMinutes) private var awayMinutes = 5
    @AppStorage(DefaultsKey.notchSessionsPhoneSendAlways) private var sendAlways = false
    @AppStorage(DefaultsKey.notchSessionsAwayChannels) private var webhooks = "[]"

    var body: some View {
        let pages = FeatureStrings.agentPages(l10n.language)
        AgentSettingsPage(title: pages.phone, lead: lead) {
            SettingsCardStack {
                SettingsRow(symbol: "hand.raised", title: pages.whatLeaves, caption: PhoneApprovalStrings.privacy) {
                    EmptyView()
                }
                .modifier(SettingsStackedCard())
                .settingsSectionAnchor(.notchAwayNotifications, cornerRadius: SettingsStackedCard.cornerRadius)
                when
                PhoneChannelSection(bridge: .shared)
                PhoneChannelSection(bridge: .discord)
                // The bot took the webhook's place: a webhook shows only once one was set up.
                if hasWebhook { AwayChannelsSettings() }
            }
        }
    }

    /// What the page is for, ending in the link to the setup guide.
    private var lead: Text {
        var guide = AttributedString(PhoneApprovalStrings.howTo)
        guide.link = URL(string: PhoneApprovalStrings.guide)
        return Text(AttributedString(PhoneApprovalStrings.hint + " ") + guide)
    }

    private var hasWebhook: Bool {
        _ = webhooks
        return !AwayChannelSettings.load().isEmpty
    }

    /// When anything goes out, on every channel.
    private var when: some View {
        SettingsFoldingCard(symbol: "clock", title: PhoneApprovalStrings.whenTitle,
                            state: sendAlways ? PhoneApprovalStrings.sendAlways
                                : String(format: PhoneApprovalStrings.awayMinutes, awayMinutes),
                            anchor: .phoneWhen) {
            SettingsSubRow(PhoneApprovalStrings.awayAfter, caption: PhoneApprovalStrings.awayHint) {
                Picker(PhoneApprovalStrings.awayAfter, selection: $awayMinutes) {
                    ForEach(PhoneSettings.awayChoices, id: \.self) { minutes in
                        Text(String(format: PhoneApprovalStrings.awayMinutes, minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(sendAlways)
            }
            SettingsSubSwitch(PhoneApprovalStrings.sendAlways, caption: PhoneApprovalStrings.quietHint, isOn: $sendAlways)
        }
    }

    /// The link as a QR code a phone's camera opens in Telegram.
    static func qrCode(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }
}

/// One bot's card, Telegram's or Discord's (#214, #497): how it stands, and
/// opened how to set the bot up, its token, the code that links a chat, and
/// once linked its switch, what it tells of and Don't send code.
struct PhoneChannelSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var bridge: TelegramBridge
    @ObservedObject private var window = SettingsWindowVisibility.shared
    @AppStorage private var enabled: Bool
    @AppStorage private var hideCode: Bool
    @AppStorage private var events: String
    @AppStorage private var feed: Bool
    @AppStorage private var screenshots: Bool
    @State private var draft = ""
    @State private var confirmingUnlink = false

    init(bridge: TelegramBridge) {
        _bridge = ObservedObject(wrappedValue: bridge)
        let keys = bridge.channel.keys
        _enabled = AppStorage(wrappedValue: false, keys.enabled)
        _hideCode = AppStorage(wrappedValue: false, keys.hideCode)
        _events = AppStorage(wrappedValue: AwayEvent.text(AwayEvent.all), keys.events)
        _feed = AppStorage(wrappedValue: true, keys.feed)
        _screenshots = AppStorage(wrappedValue: true, keys.screenshots)
    }

    private var discord: Bool { bridge.channel.kind == .discord }

    private var state: AgentPagesSummary.Channel {
        AgentPagesSummary.channel(linked: bridge.link != nil, linking: bridge.linking != nil && bridge.bot != nil,
                                  enabled: enabled)
    }

    private var tone: SettingsStatus.Tone {
        if bridge.problem != nil { return .waiting }
        switch state {
        case .off: return .off
        case .waiting: return .waiting
        case .connected: return .on
        }
    }

    var body: some View {
        // Folded, the card says what is wrong, or who it is linked to.
        SettingsFoldingCard(symbol: discord ? "bubble.left.and.bubble.right" : "paperplane",
                            title: discord ? PhoneApprovalStrings.discordTitle : PhoneApprovalStrings.telegramTitle,
                            state: bridge.problem ?? bridge.link.map(linkedText), warns: bridge.problem != nil,
                            foldedOnly: true, anchor: discord ? .phoneDiscord : .phoneTelegram) {
            SettingsStatus(text: AgentPagesSummary.channel(state, language: l10n.language), tone: tone)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                SettingsSubCaption(discord ? PhoneApprovalStrings.discordHint : PhoneApprovalStrings.telegramHint)
                if let link = bridge.link {
                    linked(link)
                } else if let linking = bridge.linking, let bot = bridge.bot {
                    code(linking, bot: bot)
                } else if let bot = bridge.bot {
                    ready(bot)
                } else {
                    setup
                }
                if let problem = bridge.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, settingsRowTextInset)
        }
        .alert(discord ? PhoneApprovalStrings.discordUnlinkTitle : PhoneApprovalStrings.unlinkConfirmTitle,
               isPresented: $confirmingUnlink) {
            Button(PhoneApprovalStrings.cancel, role: .cancel) {}
            Button(PhoneApprovalStrings.unlink, role: .destructive) { bridge.unlink() }
        } message: {
            Text(discord ? PhoneApprovalStrings.discordUnlinkConfirm : PhoneApprovalStrings.unlinkConfirm)
        }
    }

    // MARK: States

    private var setup: some View {
        VStack(alignment: .leading, spacing: 6) {
            step(1, discord ? PhoneApprovalStrings.discordStep1 : PhoneApprovalStrings.step1)
            // The links get a line of their own, so the step keeps its width.
            HStack(spacing: 12) {
                if discord {
                    Link(PhoneApprovalStrings.openDeveloperPortal, destination: URL(string: PhoneApprovalStrings.developerPortal)!)
                        .buttonStyle(.link)
                } else {
                    Link(PhoneApprovalStrings.openBotFather, destination: URL(string: "https://t.me/BotFather")!)
                        .buttonStyle(.link)
                }
                Link(PhoneApprovalStrings.howTo, destination: PhoneApprovalStrings.guide(bridge.channel.kind.rawValue))
                    .buttonStyle(.link)
            }
            .font(.callout)
            .padding(.leading, 18)
            step(2, discord ? PhoneApprovalStrings.discordStep2 : PhoneApprovalStrings.step2)
            step(3, discord ? PhoneApprovalStrings.discordStep3 : PhoneApprovalStrings.step3)
            HStack(spacing: 6) {
                SecureField(PhoneApprovalStrings.tokenPlaceholder, text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit(useToken)
                if bridge.checking {
                    ProgressView().controlSize(.small)
                } else {
                    Button(PhoneApprovalStrings.useToken, action: useToken)
                        .controlSize(.small)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func ready(_ bot: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(format: discord ? PhoneApprovalStrings.discordBotReady : PhoneApprovalStrings.botReady, bot)).font(.callout)
            HStack(spacing: 8) {
                addToServer
                Button(discord ? PhoneApprovalStrings.discordLink : PhoneApprovalStrings.linkPhone) { bridge.startLinking() }
                    .controlSize(.small)
                Button(PhoneApprovalStrings.forgetBot) { bridge.unlink() }.controlSize(.small)
            }
        }
    }

    /// Discord: the link that adds the bot to a server, once its application is known.
    @ViewBuilder private var addToServer: some View {
        if discord, let invite = bridge.inviteURL {
            Link(PhoneApprovalStrings.addToServer, destination: invite).font(.callout).fixedSize().buttonStyle(.link)
        }
    }

    private func code(_ linking: TelegramBridge.Linking, bot: String) -> some View {
        // Side by side where the column is wide enough; the QR code above the
        // words where it isn't, so the code never breaks across lines.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                qr
                // An ideal width, so the long line of text doesn't make the pair look too wide to fit.
                codeDetails(linking, bot: bot).frame(idealWidth: 300, maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 10) {
                qr
                codeDetails(linking, bot: bot)
            }
        }
    }

    /// Telegram's link as a QR code; Discord has no link that fills the code in.
    @ViewBuilder private var qr: some View {
        if let url = bridge.linkURL, let image = PhoneApprovalsSettings.qrCode(url) {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .frame(width: 132, height: 132)
                .padding(6)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel(PhoneApprovalStrings.openInTelegram)
        }
    }

    private func codeDetails(_ linking: TelegramBridge.Linking, bot: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(format: discord ? PhoneApprovalStrings.discordCodeIntro : PhoneApprovalStrings.codeIntro, bot))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text(linking.code)
                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                .tracking(3)
                .fixedSize()
                .textSelection(.enabled)
            Text(PhoneApprovalStrings.codeExpires).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                addToServer
                if let url = bridge.linkURL.flatMap(URL.init(string:)) {
                    Link(PhoneApprovalStrings.openInTelegram, destination: url).font(.callout).fixedSize()
                        .buttonStyle(.link)
                }
                Button(PhoneApprovalStrings.copyCode) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(linking.code, forType: .string)
                }
                .controlSize(.small)
                .fixedSize()
                Button(PhoneApprovalStrings.cancel) { bridge.cancelLinking() }.controlSize(.small).fixedSize()
            }
        }
        .frame(minWidth: 250, alignment: .leading)
    }

    private func linked(_ link: PhoneLink) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // The names keep their whole width; the actions sit below them.
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(enableTitle).fixedSize(horizontal: false, vertical: true)
                    SettingsSubCaption(linkedText(link))
                }
                Spacer(minLength: 12)
                Toggle(enableTitle, isOn: $enabled).labelsHidden().toggleStyle(.switch)
            }
            threadsNote
            if discord, (bridge.members ?? 0) > 1 {
                Label(PhoneApprovalStrings.discordShared, systemImage: "person.2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(PhoneApprovalStrings.sendTest) { bridge.sendTest() }.controlSize(.small).disabled(!enabled)
                // A permission missing on the server is fixed by adding the bot again.
                addToServer
                // Unlinking works with the bot switched off too: it is how the token leaves the keychain.
                Button(PhoneApprovalStrings.unlink) { confirmingUnlink = true }.controlSize(.small)
            }
            Group {
                AwayEventToggles(events: eventSet)
                Toggle(PhoneApprovalStrings.feed, isOn: $feed)
                Toggle(PhoneApprovalStrings.screenshots, isOn: $screenshots)
                Text(PhoneApprovalStrings.screenshotsHint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(PhoneApprovalStrings.hideCode, isOn: $hideCode)
                Text(PhoneApprovalStrings.hideCodeHint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(!enabled)
        }
        .toggleStyle(.checkbox)
    }

    private var enableTitle: String { discord ? PhoneApprovalStrings.discordEnable : PhoneApprovalStrings.enable }

    private func linkedText(_ link: PhoneLink) -> String {
        if discord { return String(format: PhoneApprovalStrings.discordLinkedFormat, link.name, bridge.bot ?? "the bot") }
        return String(format: PhoneApprovalStrings.linkedFormat, link.name, bridge.bot ?? "bot")
    }

    /// Whether each session gets its own thread, and how to get that.
    @ViewBuilder private var threadsNote: some View {
        if discord {
            Text(bridge.threads ? PhoneApprovalStrings.discordThreadsOn : PhoneApprovalStrings.discordThreadsOff)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if bridge.threads {
            Text(PhoneApprovalStrings.threadsOn).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(PhoneApprovalStrings.threadsOff).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link(PhoneApprovalStrings.openBotFather, destination: URL(string: "https://t.me/BotFather")!).font(.caption)
                    .buttonStyle(.link)
            }
            // Only built while the expanded card shows this hint: leaving it
            // cancels the loop and the focus watch (#688). A closed Settings
            // window keeps its page, so its visibility stops them too.
            .task(id: window.isVisible) {
                while window.isVisible, !Task.isCancelled {
                    bridge.checkThreadsForSettings()
                    try? await Task.sleep(for: .seconds(PhoneThreadsCheck.every))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                guard window.isVisible else { return }
                bridge.checkThreadsForSettings()
            }
        }
    }

    // MARK: Helpers

    private var eventSet: Binding<Set<AwayEvent>> {
        Binding(get: { AwayEvent.parse(events) ?? [] }, set: { events = AwayEvent.text($0) })
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(number).").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func useToken() {
        let token = draft
        Task {
            await bridge.useToken(token)
            if bridge.bot != nil { draft = "" }
        }
    }
}

/// Which events a channel is told of, one checkbox each (#214).
struct AwayEventToggles: View {
    @Binding var events: Set<AwayEvent>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(PhoneApprovalStrings.eventsTitle).font(.callout)
            ForEach(AwayEvent.allCases, id: \.self) { event in
                Toggle(PhoneApprovalStrings.event(event), isOn: Binding(
                    get: { events.contains(event) },
                    set: { on in if on { events.insert(event) } else { events.remove(event) } }))
            }
        }
        .toggleStyle(.checkbox)
    }
}
