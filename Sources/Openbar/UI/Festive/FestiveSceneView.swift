// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import AppKit
import SwiftUI

/// What the scene shows besides the page: today's state, or in Settings a
/// state of its own.
struct FestiveSceneState: Equatable {
    var finished = 0
    var visits = false
    var still = false
    var calm = false
    /// When a turn last finished, and until when fireworks go up.
    var cheer: CFTimeInterval?
    var fireworksUntil: CFTimeInterval = 0
    /// Counts up to call the sleigh and the fireworks at once.
    var shows = 0
    /// What the snowman says when the pointer rests on him.
    var tip = ""
}

/// Shows the winter scene (FestiveScene) and passes the pointer on to it.
/// Clicks go through it: SwiftUI hands over those that reach free ground.
final class FestiveSceneView: NSView {
    private let scene: FestiveScene
    private let picture = CALayer()
    private lazy var ticker = FestiveTicker(view: self) { [weak self] in self?.draw() }
    private var layout = FestiveScene.Layout()
    private var state = FestiveSceneState()
    private var tracking: NSTrackingArea?
    private var presses: Any?
    private var tip: (text: NSString, frame: CGRect, tag: ToolTipTag)?
    private var holding = false

    init(memory: FestiveScene.Memory) {
        scene = FestiveScene(at: CACurrentMediaTime(), memory: memory)
        super.init(frame: .zero)
        wantsLayer = true
        // One pixel a point, whatever the display.
        picture.magnificationFilter = .nearest
        picture.minificationFilter = .nearest
        layer?.addSublayer(picture)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ layout: FestiveScene.Layout, _ next: FestiveSceneState) {
        let time = CACurrentMediaTime(), before = state
        state = next
        scene.finished = next.finished
        scene.visits = next.visits
        scene.still = next.still
        scene.calm = next.calm
        if let cheer = next.cheer, cheer != before.cheer, time - cheer < 1 { scene.cheer(at: time) }
        if next.fireworksUntil != before.fireworksUntil { scene.celebrate(until: next.fireworksUntil) }
        if next.shows > before.shows { scene.show(at: time) }
        let moved = layout != self.layout
        self.layout = layout
        if moved { scene.update(layout, at: time) }
        placeTip()
        // Snow keeps to its card in the frame the card moves in.
        if moved || next != before { draw() }
    }

    private func draw() {
        guard window != nil, layout.size.width >= 1, layout.size.height >= 1 else { return ticker.stop() }
        let time = CACurrentMediaTime(), pixels = scene.draw(at: time)
        CATransaction.still {
            picture.frame = CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height)
            picture.contents = pixels.image
        }
        ticker.run(at: scene.rate(at: time))
    }

    /// Something happened in the scene: it draws at the pace that takes now.
    private func wake() {
        guard window != nil else { return }
        ticker.run(at: scene.rate(at: CACurrentMediaTime()))
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        guard newWindow == nil, window != nil else { return }
        letGo()
        ticker.stop()
        scene.leaveFloor(at: CACurrentMediaTime())
        if let presses { NSEvent.removeMonitor(presses) }
        presses = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        // A press anywhere on a card shakes its snow off, whatever else it does.
        if presses == nil {
            presses = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                if let self, event.window === self.window {
                    self.scene.shake(at: self.convert(event.locationInWindow, from: nil), time: CACurrentMediaTime())
                    self.wake()
                }
                return event
            }
        }
        draw()
    }

    // MARK: The pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
    }

    override func mouseMoved(with event: NSEvent) {
        scene.move(to: convert(event.locationInWindow, from: nil), at: CACurrentMediaTime())
        wake()
    }

    override func mouseExited(with event: NSEvent) {
        scene.leave()
        wake()
    }

    /// A press on free ground, and where it is dragged to.
    func press(at point: CGPoint) {
        scene.press(at: point, time: CACurrentMediaTime())
        if scene.holds, !holding { holding = true; NSCursor.closedHand.push() }
        wake()
    }

    func drag(to point: CGPoint) {
        scene.move(to: point, at: CACurrentMediaTime())
        wake()
    }

    func letGo() {
        scene.letGo(at: CACurrentMediaTime())
        if holding { holding = false; NSCursor.pop() }
        wake()
    }

    private func placeTip() {
        let frame = state.tip.isEmpty ? nil : scene.snowmanFrame
        guard frame != tip?.frame || frame != nil && state.tip != tip?.text as String? else { return }
        if let tip { removeToolTip(tip.tag) }
        tip = nil
        // The view does not keep the text, so this does.
        if let frame {
            let text = state.tip as NSString
            tip = (text, frame, addToolTip(frame, owner: text, userData: nil))
        }
    }
}

/// The scene in SwiftUI, with the presses that nothing above it took.
struct FestiveSceneStage: View {
    let layout: FestiveScene.Layout
    let state: FestiveSceneState
    var memory = FestiveScene.Memory.shared
    @State private var holder = Holder()
    @State private var pressed = false

    var body: some View {
        ZStack {
            Picture(layout: layout, state: state, memory: memory, holder: holder).allowsHitTesting(false)
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if pressed { holder.view?.drag(to: drag.location) }
                        else { pressed = true; holder.view?.press(at: drag.startLocation) }
                    }
                    .onEnded { _ in
                        pressed = false
                        holder.view?.letGo()
                    })
        }
        .accessibilityHidden(true)
    }

    private final class Holder { weak var view: FestiveSceneView? }

    private struct Picture: NSViewRepresentable {
        let layout: FestiveScene.Layout
        let state: FestiveSceneState
        let memory: FestiveScene.Memory
        let holder: Holder

        func makeNSView(context: Context) -> FestiveSceneView {
            let view = FestiveSceneView(memory: memory)
            holder.view = view
            return view
        }

        func updateNSView(_ view: FestiveSceneView, context: Context) { view.show(layout, state) }
    }
}

/// A page it snows behind: its size, its floor and its top row.
struct FestivePage {
    var size: CGSize
    var floor: FestiveSnow.Ground
    /// The top row from end to end, where the page has one.
    var row: ClosedRange<CGFloat>?
    /// How wide the row's sides are beside a camera.
    var besideCamera: CGFloat?
    /// The page itself fills the row's leading side.
    var leadingTaken = false
    /// Where the snowman stands: the page's top edge.
    var ground: CGFloat = 0
    var memory = FestiveScene.Memory.shared

    /// The open island's.
    static func island(_ service: NotchService) -> FestivePage {
        let geometry = service.expandedGeometry, size = service.expandedSize
        var page = FestivePage(size: size, floor: FestiveScene.floor(size: size, edge: geometry.edge, shapeFit: geometry.shapeFit,
                                                                     floatingGap: geometry.floatingGap,
                                                                     overhang: geometry.sideAlongInset))
        guard geometry.headerRowHeight > 0 else { return page }
        let band = NotchBand(geometry: geometry, contentWidth: service.contentSize.width)
        page.row = geometry.horizontalInset...(geometry.horizontalInset + service.contentSize.width)
        page.besideCamera = band.besideCamera ? band.side : nil
        page.leadingTaken = geometry.pageTop == .wrapsCamera
        // Where the page reaches beside the row, he stands on the row's own edge.
        let row = geometry.headerTopInset + geometry.headerRowHeight
        page.ground = page.leadingTaken ? row : min(geometry.pageTopInset, row + 14)
        return page
    }

    /// The sessions' panel under the menu bar.
    static func panel(_ size: CGSize) -> FestivePage {
        let inset = SessionsMenuBarSupport.horizontalInset
        let floor = FestiveSnow.Ground(key: "floor", kind: .floor, x: 0, y: size.height, width: size.width,
                                       radius: SessionsMenuBarSupport.cornerRadius)
        return FestivePage(size: size, floor: floor, row: inset...max(inset, size.width - inset),
                           ground: SessionsMenuBarSupport.headerTopInset + NotchLayout.headerHeight + NotchLayout.spacing,
                           memory: panelMemory)
    }

    /// The panel's floor is not the island's.
    private static let panelMemory = FestiveScene.Memory()
}

/// The winter scene behind a page.
struct FestiveScenery: ViewModifier {
    let page: FestivePage
    @ObservedObject private var festive = FestiveService.shared
    @ObservedObject private var l10n = L10n.shared

    init(_ page: FestivePage) { self.page = page }

    func body(content: Content) -> some View {
        content
            .environment(\.festiveSnow, festive.parts.snow)
            .backgroundPreferenceValue(FestivePlacesKey.self) { places in
                if festive.parts.snow {
                    GeometryReader { proxy in
                        FestiveSceneStage(layout: layout(of: places, in: proxy), state: state, memory: page.memory)
                    }
                    .transition(.opacity)
                }
            }
    }

    private var state: FestiveSceneState {
        FestiveSceneState(finished: festive.finished, visits: festive.parts.visits, still: festive.still, calm: festive.calm,
                          cheer: festive.sweep, fireworksUntil: festive.fireworksUntil,
                          tip: FestiveStrings.localized(l10n.language).snowmanTip
                              .replacingOccurrences(of: "%@", with: String(festive.finished)))
    }

    private func layout(of places: [FestivePlace], in proxy: GeometryProxy) -> FestiveScene.Layout {
        var layout = FestiveScene.Layout()
        layout.size = page.size
        layout.floor = page.floor
        layout.cards = FestiveScene.cards(among: places.compactMap { place in
            guard case .card(let radius) = place.role else { return nil }
            return FestiveScene.Card(key: place.key, frame: proxy[place.bounds], radius: radius, clip: place.clip.map { proxy[$0] })
        }, in: page.size)
        guard let row = page.row else { return layout }
        // The snowman stands where the top row holds nothing.
        func taken(_ side: FestivePlace.Role) -> CGRect? { places.last { $0.role == side }.map { proxy[$0.bounds] } }
        layout.clear = FestiveScene.clear(in: row, leading: taken(.leading)?.maxX, trailing: taken(.trailing)?.minX,
                                          besideCamera: page.besideCamera, leadingTaken: page.leadingTaken)
        layout.ground = page.ground
        return layout
    }
}
