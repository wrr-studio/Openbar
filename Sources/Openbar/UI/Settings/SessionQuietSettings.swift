// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

import AppKit
import SwiftUI

/// Muted and hidden folders (#310), on the Sessions page.
struct SessionFoldersSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var folders: [[String: String]] = SessionQuiet.storedFolders()

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        SettingsFoldingCard(symbol: "folder.badge.minus", title: text.quietFolders,
                            state: AgentPagesSummary.folders(folders.compactMap { $0["path"] }, language: l10n.language),
                            anchor: .sessionsFolders) {
            VStack(alignment: .leading, spacing: 10) {
                SettingsSubCaption(text.quietFoldersCaption)
                if folders.isEmpty { SettingsSubCaption(text.quietFoldersEmpty) }
                ForEach(Array(folders.enumerated()), id: \.offset) { _, folder in
                    folderRow(folder)
                }
                Button(text.quietAddFolder, action: addFolder)
            }
            .padding(.leading, settingsRowTextInset)
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in
            let stored = SessionQuiet.storedFolders()
            if stored != folders { folders = stored }
        }
    }

    private func folderRow(_ folder: [String: String]) -> some View {
        let path = folder["path"] ?? ""
        let remote = folder["remote"]
        return HStack(spacing: 8) {
            Image(systemName: folder["mode"] == "hide" ? "eye.slash" : "bell.slash")
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(remote.map { "\($0): \(path)" } ?? (path as NSString).abbreviatingWithTildeInPath)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(remote.map { "\($0): \(path)" } ?? path)
            Spacer(minLength: 8)
            Picker("", selection: Binding(
                get: { folder["mode"] == "hide" ? SessionQuiet.Mode.hide : .mute },
                set: { change(path: path, remote: remote, to: $0) }
            )) {
                Text(text.quietMute).tag(SessionQuiet.Mode.mute)
                Text(text.quietHide).tag(SessionQuiet.Mode.hide)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
            Button {
                change(path: path, remote: remote, to: nil)
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(text.quietRemove)
            .accessibilityLabel(text.quietRemove)
        }
    }

    private func change(path: String, remote: String?, to mode: SessionQuiet.Mode?) {
        SessionQuiet.setFolder(path: path, remote: remote, mode)
        folders = SessionQuiet.storedFolders()
        ClaudeSessionService.shared.syncWithPreferences()
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = text.quietAddFolder.replacingOccurrences(of: "…", with: "")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { SessionQuiet.setFolder(path: url.path, remote: nil, .mute) }
        folders = SessionQuiet.storedFolders()
        ClaudeSessionService.shared.syncWithPreferences()
    }
}

/// Quiet hours (#310), on the Sessions page: the switch, then from when to
/// when, on which days and what still gets through, once it is on.
struct SessionQuietHoursSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchSessionsQuietHours) private var hoursOn = false
    @AppStorage(DefaultsKey.notchSessionsQuietFrom) private var from = "22:00"
    @AppStorage(DefaultsKey.notchSessionsQuietTo) private var to = "08:00"
    @AppStorage(DefaultsKey.notchSessionsQuietAsksThrough) private var asksThrough = true
    @AppStorage(DefaultsKey.notchSessionsQuietFocus) private var focus = false
    @State private var days: Set<Int> = SessionQuiet.Hours.load().days

    private var text: NotchClaudeSessionStrings { FeatureStrings.notchClaudeSessions(l10n.language) }

    var body: some View {
        SettingsFoldingCard(symbol: "moon.zzz", title: text.quietHours,
                            state: hoursOn ? AgentPagesSummary.quietHours(from: from, to: to, language: l10n.language) : nil,
                            anchor: .sessionsQuietHours) {
            Toggle(text.quietHours, isOn: $hoursOn).labelsHidden().toggleStyle(.switch)
        } content: {
            SettingsSubCaption(text.quietHoursCaption).padding(.leading, settingsRowTextInset)
            if hoursOn {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        time(text.quietFrom, $from, fallback: 22 * 60)
                        time(text.quietTo, $to, fallback: 8 * 60)
                    }
                    HStack(spacing: 6) {
                        Text(text.quietDays).foregroundStyle(.secondary)
                        dayButtons
                    }
                    Toggle(isOn: $asksThrough) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(text.quietAsksThrough)
                            Text(text.quietAsksThroughCaption).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn: $focus) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(text.quietFocus)
                            Text(text.quietFocusCaption).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.checkbox)
                .padding(.leading, settingsRowTextInset)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in
            let stored = SessionQuiet.Hours.load().days
            if stored != days { days = stored }
        }
    }

    private func time(_ label: String, _ value: Binding<String>, fallback: Int) -> some View {
        let date = Binding<Date>(
            get: {
                let minutes = SessionQuiet.Hours.minutes(value.wrappedValue) ?? fallback
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                value.wrappedValue = SessionQuiet.Hours.text((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
            })
        return HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary)
            DatePicker(label, selection: date, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.stepperField)
        }
    }

    /// The week as this Mac starts it, each day a switch.
    private var dayButtons: some View {
        let calendar = Calendar.current
        let symbols = calendar.shortWeekdaySymbols
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
        return HStack(spacing: 4) {
            ForEach(order, id: \.self) { day in
                let on = days.contains(day)
                Button {
                    var next = days
                    if on { next.remove(day) } else { next.insert(day) }
                    days = next
                    UserDefaults.standard.set(next.sorted(), forKey: DefaultsKey.notchSessionsQuietDays)
                } label: {
                    Text(symbols[day])
                        .font(.caption.weight(.medium))
                        .frame(minWidth: 30, minHeight: 22)
                        .padding(.horizontal, 2)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background(on ? Color.accentColor : Color.secondary.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.weekdaySymbols[day])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
