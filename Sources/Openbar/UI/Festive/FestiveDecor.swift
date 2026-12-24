// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import AppKit
import Combine
import QuartzCore
import SwiftUI

/// What hangs around one island: the lights along its free edge, and the snow
/// that sifts through it while it is closed. The island's window is cut to its
/// outline, so they have a window of their own just over it, which lets every
/// click through. It is made when the look is first on.
final class FestiveDecor {
    /// Room around the island for the lights and their glow, and for flakes under it.
    private static let aside = (FestiveLights.depth + FestiveLights.glow).rounded(.up)
    private static let below = FestiveFlurry.reach + 4

    private unowned let panel: NotchPanel
    private let space: NotchOverlaySpace?
    /// A copy of the island on another display never opens.
    private let opens: Bool
    private let putBehindContent: (NSView) -> Void
    private(set) var window: NotchPanel?
    private let board = FestiveBoard()
    /// In the island, behind what it says: the flakes over its black, and the pointer.
    private let inside = FestiveBoard()
    private lazy var lights = FestiveLightsEngine(view: board)
    private lazy var flurry = FestiveFlurryEngine(view: board)
    private var island: FestiveIsland?
    private var reserved = CGRect.zero
    private var screen = CGRect.zero
    private var parts = FestiveParts.off
    private var calm = false
    private var subscriptions: Set<AnyCancellable> = []

    init(panel: NotchPanel, space: NotchOverlaySpace?, opens: Bool, putBehindContent: @escaping (NSView) -> Void) {
        self.panel = panel
        self.space = space
        self.opens = opens
        self.putBehindContent = putBehindContent
        let festive = FestiveService.shared
        festive.$parts.combineLatest(festive.$calm).sink { [weak self] parts, calm in
            self?.parts = parts
            self?.calm = calm
            self?.sync()
        }.store(in: &subscriptions)
        festive.$mood.sink { [weak self] in self?.show(mood: $0) }.store(in: &subscriptions)
        festive.$sweep.dropFirst().compactMap { $0 }.sink { [weak self] start in
            guard let self, self.window != nil else { return }
            self.lights.sweep(from: start)
            self.flurry.shake(14)
        }.store(in: &subscriptions)
    }

    private func show(mood: FestiveLights.Mood) {
        guard window != nil else { return }
        lights.mood = mood
        flurry.mood = mood
    }

    /// Whether it shows, after the look, the island or its window changed.
    func sync() {
        let wanted = parts.lights || parts.snow
        guard wanted || window != nil else { return }
        let window = self.window ?? makeWindow(), service = NotchService.shared
        // In full screen only the camera is left, and capture controls stay plain.
        let bare = opens && (service.fullscreenCompact || service.captureControls != nil)
        let shows = panel.isVisible && !bare && wanted
        if shows != window.isVisible {
            if shows {
                window.alphaValue = panel.alphaValue
                place()
                window.orderFrontRegardless()
            } else { window.orderOut(nil) }
        }
        flurry.away = opens && service.expanded
        lights.layer.isHidden = !parts.lights
        lights.calm = calm
        lights.shown = shows && parts.lights
        flurry.shown = shows && parts.snow && !calm
    }

    /// Takes the island's level and capture policy.
    func syncLook() {
        guard let window else { return }
        window.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        window.sharingType = panel.sharingType
    }

    private func makeWindow() -> NotchPanel {
        let window = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = panel.collectionBehavior
        window.setAccessibilityHidden(true)
        window.contentView = board
        self.window = window
        space?.add(window)
        syncLook()
        board.layer?.addSublayer(flurry.outside)
        board.layer?.addSublayer(lights.layer)
        inside.layer?.addSublayer(flurry.inside)
        inside.pointed = { [weak self] event in
            guard let self, let island = self.island else { return }
            self.lights.point(at: island.local(NSEvent.mouseLocation), dx: event.deltaX)
        }
        inside.entered = { [weak self] in self?.flurry.shake(7, often: false) }
        inside.left = { [weak self] in self?.lights.leave() }
        putBehindContent(inside)
        show(mood: FestiveService.shared.mood)
        if opens {
            // Read once the change is in place.
            NotchService.shared.objectWillChange.receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.sync() }.store(in: &subscriptions)
        }
        place()
        return window
    }

    /// The island is drawn at `island` now, and `moves` on; its window reserves `reserved` of `screen` for it.
    func follow(_ island: FestiveIsland, reserved: CGRect, screen: CGRect, moves: Bool) {
        self.island = island
        self.reserved = reserved
        self.screen = screen
        if window != nil { place(moves: moves) }
    }

    /// The system moves the island, and the app its lights. Should the app be
    /// busy with the page that opens, they go out until they catch up.
    private func goOutWhenLate(_ moves: Bool) {
        let layer = lights.layer, key = "late"
        guard moves else { return layer.removeAnimation(forKey: key) }
        let late = CAKeyframeAnimation(keyPath: "opacity")
        late.values = [layer.opacity, layer.opacity, 0, 0, layer.opacity]
        late.keyTimes = [0, 0.035, 0.085, 0.9, 1]
        late.duration = 1
        layer.add(late, forKey: key)
    }

    private func place(moves: Bool = false) {
        guard let window, let island else { return }
        let frame = CGRect(x: reserved.minX - Self.aside, y: reserved.minY - Self.below,
                           width: reserved.width + 2 * Self.aside, height: reserved.height + Self.below + Self.aside)
            .intersection(screen)
        guard !frame.isEmpty else { return }
        CATransaction.still {
            if window.frame != frame { window.setFrame(frame, display: false) }
            lights.layer.position = CGPoint(x: island.frame.minX - frame.minX, y: frame.maxY - island.frame.maxY)
            // They go with an island that slides out of sight.
            lights.layer.opacity = Float(min(1, max(0, (island.edge.local(island.frame.size).height - 4) / 14)))
            goOutWhenLate(moves)
            let origin = flurry.follow(island)
            // On whole points, so its flakes stay square.
            let middle = CGPoint(x: (island.frame.minX + origin.x).rounded(), y: (island.frame.maxY - origin.y).rounded())
            flurry.outside.position = CGPoint(x: middle.x - frame.minX, y: frame.maxY - middle.y)
            if let canvas = inside.superview, inside.frame != canvas.bounds { inside.frame = canvas.bounds }
            if inside.window != nil { flurry.inside.position = inside.convert(panel.convertPoint(fromScreen: middle), from: nil) }
        }
        lights.follow(island)
    }

    func close() {
        subscriptions.removeAll()
        guard let window else { return }
        lights.stop()
        flurry.stop()
        inside.removeFromSuperview()
        window.orderOut(nil)
        window.contentView = nil
        self.window = nil
    }
}

/// A plain view to draw layers in, its points running down, that no click
/// lands on. Over an island it hears where the pointer is.
final class FestiveBoard: NSView {
    var pointed: ((NSEvent) -> Void)?
    var entered: (() -> Void)?
    var left: (() -> Void)?
    private var tracking: NSTrackingArea?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil, pointed != nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
    }

    override func mouseEntered(with event: NSEvent) { entered?() }
    override func mouseMoved(with event: NSEvent) { pointed?(event) }
    override func mouseExited(with event: NSEvent) { left?() }
}

/// The lights around an island drawn in a page of Settings, with room for
/// them on every side.
struct FestiveLightsPicture: NSViewRepresentable {
    static let room = (FestiveLights.depth + FestiveLights.glow).rounded(.up)

    let size: CGSize
    let shapeFit: NotchShapeFit
    let floatingGap: CGFloat?
    let calm: Bool

    func makeCoordinator() -> Holder { Holder() }

    func makeNSView(context: Context) -> FestiveBoard {
        let holder = context.coordinator, board = holder.board
        holder.lights.layer.position = CGPoint(x: Self.room, y: Self.room)
        board.layer?.addSublayer(holder.lights.layer)
        board.pointed = { [weak holder] event in
            guard let holder else { return }
            let point = holder.board.convert(event.locationInWindow, from: nil)
            holder.lights.point(at: CGPoint(x: point.x - Self.room, y: point.y - Self.room), dx: event.deltaX)
        }
        board.left = { [weak holder] in holder?.lights.leave() }
        return board
    }

    func updateNSView(_ board: FestiveBoard, context: Context) {
        let lights = context.coordinator.lights
        lights.calm = calm
        lights.follow(FestiveIsland(frame: CGRect(origin: .zero, size: size), edge: .top, shapeFit: shapeFit,
                                    floatingGap: floatingGap))
        lights.shown = true
    }

    static func dismantleNSView(_ board: FestiveBoard, coordinator: Holder) { coordinator.lights.stop() }

    final class Holder {
        let board = FestiveBoard()
        private(set) lazy var lights = FestiveLightsEngine(view: board)
    }
}
