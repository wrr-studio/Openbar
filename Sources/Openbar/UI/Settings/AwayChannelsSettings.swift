// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import SwiftUI

/// A Discord webhook set up before Discord's bot (#214), which only tells: the
/// Phone page's last card. It shows its switch, the events it hears of, Don't
/// send code, Send a test message and Remove. A new one can't be added: the
/// bot took its place (#497).
struct AwayChannelsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var notifier = AwayNotifier.shared
    @AppStorage(DefaultsKey.notchSessionsAwayChannels) private var stored = "[]"
    @State private var removing: AwayChannelKind?

    private var channels: [AwayChannelSettings] {
        _ = stored
        return AwayChannelSettings.load()
    }

    var body: some View {
        let on = channels.contains(where: \.enabled)
        SettingsFoldingCard(symbol: "link", title: PhoneApprovalStrings.channelsTitle, anchor: .phoneWebhook) {
            SettingsStatus(text: AgentPagesSummary.channel(on ? .connected : .off, language: l10n.language),
                           tone: on ? .on : .off)
        } content: {
            ForEach(channels) { channel in
                row(channel)
                    .padding(.leading, settingsRowTextInset)
            }
        }
        .alert(String(format: PhoneApprovalStrings.removeConfirmTitle, removing?.title ?? ""),
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(PhoneApprovalStrings.cancel, role: .cancel) { removing = nil }
            Button(PhoneApprovalStrings.remove, role: .destructive) {
                if let kind = removing { notifier.remove(kind) }
                removing = nil
            }
        } message: {
            Text(PhoneApprovalStrings.removeConfirm)
        }
    }

    // MARK: A channel

    private func row(_ channel: AwayChannelSettings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.kind.title).font(.callout.weight(.semibold))
                    Text(PhoneApprovalStrings.channelHint(channel.kind)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle(PhoneApprovalStrings.on, isOn: binding(channel, \.enabled)).labelsHidden().toggleStyle(.switch)
            }
            if channel.kind == .discord, notifier.discordBot {
                // Nothing would come twice: the bot speaks instead, while it can send.
                Label(PhoneApprovalStrings.webhookReplaced, systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if notifier.secretsRead, notifier.secrets[channel.kind] == nil {
                // Settings brought over from another Mac, without the keychain item.
                Label(PhoneApprovalStrings.channelIncomplete(channel.kind), systemImage: "key")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let problem = notifier.problems[channel.kind] {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Group {
                AwayEventToggles(events: Binding(get: { channel.eventSet }, set: { events in
                    var next = channel
                    next.events = AwayEvent.allCases.filter(events.contains).map(\.rawValue)
                    notifier.update(next)
                }))
                Toggle(PhoneApprovalStrings.hideCode, isOn: binding(channel, \.hideCode)).toggleStyle(.checkbox)
            }
            .disabled(!channel.enabled)
            HStack(spacing: 8) {
                if notifier.busy.contains(channel.kind) {
                    ProgressView().controlSize(.small)
                } else {
                    Button(PhoneApprovalStrings.sendTest) { notifier.sendTest(channel.kind) }
                        .disabled(!channel.enabled || notifier.secrets[channel.kind] == nil)
                }
                Button(PhoneApprovalStrings.remove) { removing = channel.kind }
                Link(PhoneApprovalStrings.howTo, destination: PhoneApprovalStrings.guide(channel.kind.rawValue)).font(.caption)
                    .buttonStyle(.link)
            }
            .controlSize(.small)
        }
    }

    private func binding(_ channel: AwayChannelSettings, _ path: WritableKeyPath<AwayChannelSettings, Bool>) -> Binding<Bool> {
        Binding(get: { channel[keyPath: path] }, set: { value in
            var next = channel
            next[keyPath: path] = value
            notifier.update(next)
        })
    }
}
