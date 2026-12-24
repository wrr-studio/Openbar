// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import AppKit
import QuartzCore

/// When the next frame of something festive is due: with the display while it
/// moves, on the shared beat (FestiveBeat) while it only changes, or never.
/// Nothing is due while the window is out of sight.
final class FestiveTicker {
    private weak var view: NSView?
    private let fire: () -> Void
    private var link: CADisplayLink?
    private var timer: Timer?
    private weak var watched: NSWindow?
    private var watch: NSObjectProtocol?

    init(view: NSView, fire: @escaping () -> Void) {
        self.view = view
        self.fire = fire
    }

    deinit {
        stop()
        if let watch { NotificationCenter.default.removeObserver(watch) }
    }

    /// In sight. Hidden, it asks for a frame once the window is back.
    private var seen: Bool {
        guard let window = view?.window else { return false }
        if watched !== window {
            if let watch { NotificationCenter.default.removeObserver(watch) }
            watched = window
            watch = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                           object: window, queue: .main) { [weak self] _ in
                if let self, self.seen { self.fire() }
            }
        }
        return window.occlusionState.contains(.visible)
    }

    func stop() {
        link?.invalidate(); link = nil
        timer?.invalidate(); timer = nil
    }

    /// The next frame at `rate` a second; none for 0.
    func run(at rate: Double) {
        guard rate >= FestiveScene.everyFrame else {
            if rate > 0 { wait(FestiveBeat.wait(rate: rate, at: CACurrentMediaTime())) } else { stop() }
            return
        }
        guard seen else { return stop() }
        timer?.invalidate(); timer = nil
        guard link == nil, let view else { return }
        let next = view.displayLink(target: Target(self), selector: #selector(Target.fire))
        next.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: Float(rate), preferred: Float(rate))
        next.add(to: .main, forMode: .common)
        link = next
    }

    /// One frame after this many seconds.
    func wait(_ seconds: Double) {
        stop()
        guard seen else { return }
        let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            self?.timer = nil
            self?.fire()
        }
        next.tolerance = min(0.5, seconds * 0.1)
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    /// A display link retains its target, so it holds the ticker weakly.
    private final class Target: NSObject {
        weak var ticker: FestiveTicker?
        init(_ ticker: FestiveTicker) { self.ticker = ticker }
        @objc func fire() { ticker?.fire() }
    }
}

extension CATransaction {
    /// Changes layers at once, without Core Animation's own fades.
    static func still(_ changes: () -> Void) {
        begin()
        setDisableActions(true)
        changes()
        commit()
    }
}

extension FestiveColor {
    func cgColor(_ alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }
}

extension FestivePixels {
    var image: CGImage? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData) else { return nil }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }
}
