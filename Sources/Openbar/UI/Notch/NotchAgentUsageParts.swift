// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore
import SwiftUI

// A usage card's pieces: the ring with a slowly turning sphere of dots inside
// and the share under it, the bar each window fills, and the motion that
// brings the cards in. The Windows and Linux island draws the same
// (windows/src/agents/UsageParts.tsx).

extension AgentProvider {
    /// A usage card's ring and bars: Claude in amber, Codex in near-white,
    /// the others in their own color.
    var usageTint: Color {
        switch self {
        case .claude: return Color(red: 0.91, green: 0.69, blue: 0.29)
        case .codex: return Color(red: 0.91, green: 0.91, blue: 0.93)
        case .opencode, .copilot, .grok: return tint
        }
    }

    /// The dots of the sphere inside the ring: a lighter shade of the ring.
    var usageDots: NSColor {
        switch self {
        case .claude: return NSColor(red: 0.96, green: 0.79, blue: 0.61, alpha: 1)
        case .codex: return .white
        case .opencode: return NSColor(red: 0.62, green: 0.94, blue: 0.82, alpha: 1)
        case .copilot: return NSColor(red: 0.66, green: 0.93, blue: 0.87, alpha: 1)
        case .grok: return NSColor(red: 0.80, green: 0.92, blue: 0.73, alpha: 1)
        }
    }
}

/// Red only once a window is all but spent; the card's own color until then.
func agentUsageTint(_ provider: AgentProvider, usedFraction: Double) -> Color {
    usedFraction >= 0.95 ? .red : provider.usageTint
}

enum NotchAgentUsageLayout {
    static let ringSize: CGFloat = 60
    static let ringLine: CGFloat = 5
    static let sphereSize: CGFloat = ringSize - ringLine * 2 - 6
    /// Where spending would be if spread evenly shows only inside the bar.
    static let paceRange = 0.02...0.98
}

/// Points spread evenly over a unit sphere (a Fibonacci lattice).
enum NotchAgentSphere {
    struct Dot { let x: Double; let y: Double; let z: Double }

    static func dots(_ count: Int) -> [Dot] {
        let golden = Double.pi * (3 - 5.0.squareRoot())
        return (0..<count).map { index in
            let y = 1 - 2 * (Double(index) + 0.5) / Double(count)
            let radius = (1 - y * y).squareRoot()
            let angle = golden * Double(index)
            return Dot(x: cos(angle) * radius, y: y, z: sin(angle) * radius)
        }
    }

    static let tilt = 0.38

    /// Where a dot sits after the sphere turned by `angle` and leaned toward
    /// the viewer: x and y in -1…1, and how near it is, 0 behind to 1 in front.
    static func project(_ dot: Dot, angle: Double) -> (x: Double, y: Double, depth: Double) {
        let x = dot.x * cos(angle) + dot.z * sin(angle)
        let z0 = -dot.x * sin(angle) + dot.z * cos(angle)
        let y = dot.y * cos(tilt) - z0 * sin(tilt)
        let z = dot.y * sin(tilt) + z0 * cos(tilt)
        return (x, y, (z + 1) / 2)
    }
}

/// The sphere as Core Animation layers: each dot's turn is a looping keyframe
/// animation the render server plays, so the SwiftUI graph never redraws for
/// it, the same reason NotchAgentPulse is native.
struct NotchAgentSphereView: NSViewRepresentable {
    let color: NSColor
    let working: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> NotchAgentSphereLayerView {
        NotchAgentSphereLayerView(size: NotchAgentUsageLayout.sphereSize)
    }

    func updateNSView(_ view: NotchAgentSphereLayerView, context: Context) {
        view.update(color: color, working: working, animated: !reduceMotion)
    }
}

final class NotchAgentSphereLayerView: NSView {
    private static let dots = NotchAgentSphere.dots(210)
    /// One turn, in seconds, while the agent rests; it turns faster at work.
    private static let period: CFTimeInterval = 18
    private static let workingSpeed: Float = 2.4
    private static let keyframes = 48

    private let size: CGFloat
    private let container = CALayer()
    private var color: NSColor?
    private var animated: Bool?
    private var working = false

    init(size: CGFloat) {
        self.size = size
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        wantsLayer = true
        layer?.addSublayer(container)
        container.frame = bounds
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: size, height: size) }

    override func layout() {
        super.layout()
        container.frame = bounds
    }

    func update(color: NSColor, working: Bool, animated: Bool) {
        if self.color != color || self.animated != animated {
            self.color = color
            self.animated = animated
            build()
        }
        if self.working != working {
            self.working = working
            setSpeed(working && animated ? Self.workingSpeed : 1)
        }
    }

    /// Changes how fast the sphere turns without a jump in where it is.
    private func setSpeed(_ speed: Float) {
        let now = CACurrentMediaTime()
        container.timeOffset = container.convertTime(now, from: nil)
        container.beginTime = now
        container.speed = speed
    }

    private func build() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.sublayers?.forEach { $0.removeFromSuperlayer() }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        for turn in Self.turns(size: size) {
            let layer = CALayer()
            layer.contentsScale = scale
            layer.backgroundColor = color?.cgColor
            layer.bounds = CGRect(x: 0, y: 0, width: 2.04, height: 2.04)
            layer.cornerRadius = 1.02
            layer.position = turn.position
            layer.opacity = turn.opacity
            layer.transform = CATransform3DMakeScale(turn.scale, turn.scale, 1)
            // Core Animation copies an animation as it is added, so every sphere shares one.
            if animated == true { layer.add(turn.animation, forKey: "turn") }
            container.addSublayer(layer)
        }
        CATransaction.commit()
    }

    private struct Turn {
        let position: CGPoint
        let opacity: Float
        let scale: CGFloat
        let animation: CAAnimationGroup
    }

    /// Each dot's place and loop depend only on the sphere's size, so they are
    /// worked out once: done for every sphere, they held the main thread for
    /// milliseconds each time the AI page opened.
    private static var turnsBySize: [CGFloat: [Turn]] = [:]

    private static func turns(size: CGFloat) -> [Turn] {
        if let turns = turnsBySize[size] { return turns }
        let half = size / 2
        let radius = Double(half - 1.8)
        let start = 0.6
        let turns = dots.map { dot in
            let place = { (angle: Double) -> (CGPoint, Float, CGFloat) in
                let point = NotchAgentSphere.project(dot, angle: angle)
                return (CGPoint(x: half + CGFloat(point.x * radius), y: half - CGFloat(point.y * radius)),
                        Float(0.16 + 0.84 * point.depth * point.depth),
                        CGFloat(0.4 + 0.62 * point.depth))
            }
            let first = place(start)
            let frames = (0...keyframes).map { place(start + 2 * .pi * Double($0) / Double(keyframes)) }
            let position = CAKeyframeAnimation(keyPath: "position")
            position.values = frames.map { NSValue(point: $0.0) }
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.values = frames.map(\.1)
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = frames.map(\.2)
            let group = CAAnimationGroup()
            group.animations = [position, opacity, scale]
            group.duration = period
            group.repeatCount = .infinity
            group.isRemovedOnCompletion = false
            return Turn(position: first.0, opacity: first.1, scale: first.2, animation: group)
        }
        turnsBySize[size] = turns
        return turns
    }
}

/// The ring filled by one limit's share, the sphere inside, and the
/// share in large type under it; it fills from empty when it appears.
struct NotchAgentUsageGauge: View {
    /// 0…1, or nil without a reading: an empty track and a dash.
    let value: Double?
    /// The limit and its share in words, for VoiceOver.
    var label: String? = nil
    let tint: Color
    let dots: NSColor
    let working: Bool
    var dimmed = false
    @State private var entered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = value.map { $0.isFinite ? min(1, max(0, $0)) : 0 } ?? 0
        let shown = entered || reduceMotion ? fraction : 0
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(.white.opacity(0.13), lineWidth: NotchAgentUsageLayout.ringLine)
                if value != nil {
                    Circle()
                        .trim(from: 0, to: shown)
                        .stroke(tint, style: StrokeStyle(lineWidth: NotchAgentUsageLayout.ringLine, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .opacity(shown > 0 ? 1 : 0)
                }
                NotchAgentSphereView(color: dots, working: working)
                    .frame(width: NotchAgentUsageLayout.sphereSize, height: NotchAgentUsageLayout.sphereSize)
            }
            .padding(NotchAgentUsageLayout.ringLine / 2)
            .frame(width: NotchAgentUsageLayout.ringSize, height: NotchAgentUsageLayout.ringSize)
            Text(value == nil ? "—" : AgentFormat.percent(shown))
                .font(.system(size: 19, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: shown))
                .lineLimit(1)
                .fixedSize()
        }
        .opacity(dimmed ? 0.6 : 1)
        .animation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 1.1), value: shown)
        .onAppear {
            guard !entered else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { entered = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? "")
        .accessibilityHidden(label == nil)
    }
}

/// A thicker capsule than the other cards' meters, filling from empty when it
/// appears, with the pace tick.
struct NotchAgentUsageBar: View {
    let value: Double
    var pace: Double?
    var tint: Color
    var dimmed = false
    @State private var entered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = value.isFinite ? min(1, max(0, value)) : 0
        let shown = entered || reduceMotion ? fraction : 0
        // Only the capsule takes room; the pace tick reaches past it, as on
        // Windows and Linux, so the rows keep the card's height.
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(.white.opacity(0.12))
                Capsule(style: .continuous)
                    .fill(tint.opacity(dimmed ? 0.45 : 1))
                    .frame(width: shown > 0 ? max(5, proxy.size.width * shown) : 0)
            }
            .overlay(alignment: .leading) {
                if let pace, pace.isFinite, NotchAgentUsageLayout.paceRange.contains(pace) {
                    RoundedRectangle(cornerRadius: 0.75)
                        .fill(.white.opacity(0.7))
                        .frame(width: 1.5, height: 9)
                        .offset(x: proxy.size.width * pace - 0.75)
                }
            }
        }
        .frame(height: 5)
        .animation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 1.0), value: shown)
        .onAppear {
            guard !entered else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { entered = true }
        }
        .accessibilityHidden(true)
    }
}

/// Cards come in one after another as the page opens: up, unblurred and to
/// full size. Still under Reduce Motion.
struct NotchAgentEntrance: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let visible = shown || reduceMotion
        content
            .opacity(visible ? 1 : 0)
            .scaleEffect(visible ? 1 : 0.97)
            .offset(y: visible ? 0 : 10)
            .blur(radius: visible ? 0 : 3)
            .onAppear {
                guard !shown, !reduceMotion else { return }
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.56).delay(Double(index) * 0.055)) {
                    shown = true
                }
            }
    }
}
