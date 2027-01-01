// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// The floating permission guide: a small non-activating card that appears
/// when a permission request sends the person to System Settings, walks them
/// through the three steps and notices the grant by itself (the app's
/// permission refresh already observes it). The trip to System Settings and
/// back is where most people give up; this card keeps them company.
///
/// Nothing exists while the card is hidden: the window, the hosting view and
/// the Combine subscription are created on show and released on dismiss.
final class PermissionGuideOverlay {
    static let shared = PermissionGuideOverlay()

    /// Onboarding walks the person through permissions with its own UI, so
    /// the floating card stays out of its way.
    static var suppressed = false

    private var panel: NSPanel?
    private var grantWatcher: AnyCancellable?
    private var dismissWork: DispatchWorkItem?
    private var staleWork: DispatchWorkItem?
    private let pollingDemandID = UUID()
    /// Long enough for the trip to System Settings and back; short enough
    /// that someone staring at a switch that is already on is not left alone.
    private static let staleAfter: TimeInterval = 12

    private init() {}

    /// Apps already named to the person, so each one is said once.
    private var deniedShown: Set<String> = []

    /// A changed grant makes every earlier notice old news.
    func forgetDenied() {
        deniedShown.removeAll()
        if showsDenied { dismiss() }
    }

    private var showsDenied = false

    /// Says that a feature was used in an app left out of the permission.
    func showDenied(pid: pid_t) {
        guard !Self.suppressed, panel == nil,
              let app = NSRunningApplication(processIdentifier: pid),
              deniedShown.insert(app.bundleIdentifier ?? "\(pid)").inserted else { return }
        present(PermissionDeniedCard(app: app.localizedName ?? app.bundleIdentifier ?? "",
                                     icon: app.icon) { [weak self] in self?.dismiss() })
        showsDenied = true
        scheduleDismiss(after: 12)
    }

    /// `everyApp`: whether the feature that asks needs every app, so a grant
    /// for chosen apps doesn't finish the card.
    func show(for kind: PermissionKind, everyApp: Bool = false) {
        guard !Self.suppressed else { return }
        Permissions.shared.setActivePermissionSurface(pollingDemandID, visible: false)
        dismissWork?.cancel()
        dismissWork = nil
        staleWork?.cancel()
        staleWork = nil
        grantWatcher = nil
        panel?.orderOut(nil)
        panel = nil
        showsDenied = false

        let language = L10n.shared.language
        let guide = FeatureStrings.permissionGuide(language)
        let permissionName = kind == .accessibility
            ? Permissions.accessibilityName
            : L10n.shared.s.permissionScreenRecording
        let model = PermissionGuideModel()
        let scoped = kind == .accessibility && PrivacySettings.supportsScopedAccess
        model.partial = scoped && Permissions.shared.accessibilityIsPartial
        let view = PermissionGuideCard(guide: guide, permissionName: permissionName,
                                       kind: kind, scope: scoped ? FeatureStrings.permissionScope(language) : nil,
                                       everyApp: everyApp, model: model,
                                       onStartOver: { Permissions.shared.startOver(kind) },
                                       onRelaunch: { appDelegate()?.relaunchApp() }) { [weak self] in
            self?.dismiss()
        }
        let stale = DispatchWorkItem { model.stale = true }
        staleWork = stale
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.staleAfter, execute: stale)

        present(view)
        Permissions.shared.setActivePermissionSurface(pollingDemandID, visible: true)

        let granted = kind == .accessibility
            ? Permissions.shared.$accessibilityScope.map { [weak model] scope in
                // Choosing apps in the page is an answer of its own: the card
                // says what it covers, and stays only for a feature that
                // needs every app.
                model?.partial = scope == .partial
                return everyApp ? scope.coversEveryApp : scope.isGranted
            }.eraseToAnyPublisher()
            : Permissions.shared.$screenRecording.eraseToAnyPublisher()
        grantWatcher = granted
            .removeDuplicates()
            .filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                model.granted = !model.partial
                model.stale = false
                self?.staleWork?.cancel()
                // Granted is the end of the wait either way, so the fast
                // polling this card asked for stops here, whether the card
                // leaves or stays.
                if let self { Permissions.shared.setActivePermissionSurface(self.pollingDemandID, visible: false) }
                // Screen Recording applies to a fresh process only, so the
                // card stays with a Relaunch button instead of leaving.
                if kind == .accessibility { self?.scheduleDismiss(after: model.partial ? 5 : 1.6) }
            }
    }

    private func present(_ view: some View) {
        let host = NSHostingView(rootView: view.brandControlTint())
        let size = host.fittingSize
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? .zero
        let frame = NSRect(x: visible.maxX - size.width - 20,
                           y: visible.maxY - size.height - 20,
                           width: size.width, height: size.height)

        // Non-activating, so System Settings keeps focus while the card
        // floats above it; joins every Space so the trip back finds it.
        let panel = OverlayPanel(contentRect: frame,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = host
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// The success beat stays on screen for a moment, then the card leaves.
    private func scheduleDismiss(after delay: TimeInterval) {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func dismiss() {
        dismissWork?.cancel()
        dismissWork = nil
        staleWork?.cancel()
        staleWork = nil
        grantWatcher = nil
        panel?.orderOut(nil)
        panel = nil
        showsDenied = false
        Permissions.shared.setActivePermissionSurface(pollingDemandID, visible: false)
    }
}

/// The card's mutable state: `granted` flips once when the grant arrives;
/// `stale` once the wait has gone on long enough that the usual cause is an
/// entry left by an earlier copy of the app.
private final class PermissionGuideModel: ObservableObject {
    @Published var granted = false
    /// Given for chosen apps only.
    @Published var partial = false
    @Published var stale = false
}

private struct PermissionGuideCard: View {
    let guide: PermissionGuideStrings
    let permissionName: String
    let kind: PermissionKind
    /// Set on macOS 27.3 and later, where the page takes other steps.
    let scope: PermissionScopeStrings?
    let everyApp: Bool
    @ObservedObject var model: PermissionGuideModel
    let onStartOver: () -> Void
    let onRelaunch: () -> Void
    let onClose: () -> Void

    private var steps: [String] {
        scope?.steps(widening: model.partial && everyApp) ?? [guide.stepOpen, guide.stepToggle, guide.stepReturn]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.brandAccent)
                Text(guide.title)
                    .font(.system(size: 13, weight: .semibold))
                // The first step names the page there, whole.
                if scope == nil {
                    Text(permissionName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 12)
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(guide.closeHelp)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    stepRow(index + 1, step)
                }
            }

            HStack(spacing: 7) {
                if model.granted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(guide.granted)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.green)
                    if kind == .screenRecording {
                        Spacer(minLength: 8)
                        Button(guide.relaunch, action: onRelaunch)
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                    }
                } else if let scope, model.partial {
                    Image(systemName: "circle.lefthalf.filled")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scope.partial)
                            .font(.system(size: 12, weight: .semibold))
                        Text(everyApp ? scope.everyAppNote : scope.partialNote)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                    Text(guide.waiting)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 2)

            if let scope, !model.granted {
                if model.stale, !model.partial {
                    Text(scope.staleHint)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // The link may stop at the overview, and the page is easily
                // closed while confirming, so the way back stays at hand.
                // Nothing here resets the entry: it holds the chosen apps.
                Button(L10n.shared.s.permissionOpenSettings) { Permissions.shared.openAccessibilitySettings() }
                    .controlSize(.small)
            } else if model.stale, !model.granted {
                VStack(alignment: .leading, spacing: 6) {
                    Text(guide.staleHint)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(guide.startOver, action: onStartOver)
                        .controlSize(.small)
                }
                .padding(.top, 2)
            }
        }
        .permissionCardSurface()
        .animation(.easeOut(duration: 0.2), value: model.granted)
        .animation(.easeOut(duration: 0.2), value: model.stale)
    }

    private func stepRow(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Color.brandOnAccent)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.brandAccent))
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private extension View {
    func permissionCardSurface() -> some View {
        padding(14)
            .frame(width: 320, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
            )
    }
}

/// A feature was used in an app the person left out of the permission.
private struct PermissionDeniedCard: View {
    @ObservedObject private var l10n = L10n.shared
    let app: String
    let icon: NSImage?
    let onClose: () -> Void

    private var scope: PermissionScopeStrings { FeatureStrings.permissionScope(l10n.language) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(scope.denied(app))
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(scope.partialNote)\n\(scope.appControlPath)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(l10n.s.permissionOpenSettings) {
                    Permissions.shared.openAccessibilitySettings()
                    onClose()
                }
                .controlSize(.small)
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help(FeatureStrings.permissionGuide(l10n.language).closeHelp)
        }
        .permissionCardSurface()
    }
}
