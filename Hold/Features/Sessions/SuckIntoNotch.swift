import AppKit
import QuartzCore
import ScreenCaptureKit

/// The window-session animations.
///
/// **In** (Save & Clear): snapshots are laid over the screen 1:1 over every real window,
/// we wait until the overlay's first frame is presented AND the real windows underneath have
/// finished hiding/minimizing, and THEN each snapshot glides smoothly along a curved path into
/// the notch — zero flicker, zero straggler windows behind moving snapshots, zero abrupt cutoffs.
///
/// **Out** (Restore): the same in reverse. Snapshots unfurl out of the notch to their exact
/// saved frames while real apps un-hide & un-minimize underneath, then dissolve seamlessly.
enum SuckIntoNotch {
    struct Shot: @unchecked Sendable {
        let windowID: CGWindowID
        let image: CGImage
        /// Global, top-left origin (CoreGraphics / ScreenCaptureKit space).
        let frame: CGRect
        /// 0 = frontmost.
        let order: Int
    }

    static let duration: CFTimeInterval = 0.72
    private static let stagger: CFTimeInterval = 0.045
    private static let maxStagger: CFTimeInterval = 0.34

    // MARK: capture

    /// Creates crisp obsidian fallback cards for every window when Screen Recording isn't
    /// available yet, so the signature curved suction animation always plays cleanly.
    static func fallbackShots(_ windows: [WindowInfo]) -> [Shot] {
        windows.enumerated().compactMap { i, win in
            guard let card = makeFallbackCard(for: win) else { return nil }
            return Shot(windowID: win.id, image: card, frame: win.frame, order: i)
        }
    }

    /// Full-quality snapshots of every given window, captured in parallel.
    /// Any window that ScreenCaptureKit cannot capture (e.g. protected content) gets a crisp
    /// obsidian fallback card so no window abruptly vanishes without animating.
    static func capture(_ windows: [WindowInfo]) async -> [Shot] {
        guard !windows.isEmpty else { return [] }
        let scByID: [CGWindowID: SCWindow]
        if let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) {
            var map: [CGWindowID: SCWindow] = [:]
            map.reserveCapacity(content.windows.count)
            for w in content.windows { map[w.windowID] = w }
            scByID = map
        } else {
            scByID = [:]
        }

        return await withTaskGroup(of: Shot?.self) { group in
            for (i, win) in windows.enumerated() {
                let scWindow = scByID[win.id]
                group.addTask {
                    if let scWindow, let captured = await shot(scWindow, order: i) {
                        return captured
                    }
                    if let fallback = makeFallbackCard(for: win) {
                        return Shot(windowID: win.id, image: fallback, frame: win.frame, order: i)
                    }
                    return nil
                }
            }
            var out: [Shot] = []
            out.reserveCapacity(windows.count)
            for await s in group { if let s { out.append(s) } }
            return out.sorted { $0.order < $1.order }
        }
    }

    private static func shot(_ w: SCWindow, order: Int) async -> Shot? {
        let f = w.frame
        guard f.width > 40, f.height > 40 else { return nil }
        let scale = min(2, 1680 / max(f.width, f.height))
        let config = SCStreamConfiguration()
        config.width = max(1, Int(f.width * scale))
        config.height = max(1, Int(f.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        guard let img = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: w),
            configuration: config
        ) else { return nil }
        return Shot(windowID: w.windowID, image: img, frame: f, order: order)
    }

    /// Crisp dark obsidian fallback snapshot when a window cannot be pixel-captured.
    private static func makeFallbackCard(for win: WindowInfo) -> CGImage? {
        let f = win.frame
        guard f.width > 40, f.height > 40 else { return nil }
        let scale: CGFloat = min(1.5, 900 / max(f.width, f.height))
        let w = max(64, Int((f.width * scale).rounded()))
        let h = max(64, Int((f.height * scale).rounded()))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setFillColor(NSColor(hex: 0x131315, alpha: 0.96).cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(rect.insetBy(dx: 1, dy: 1))
        return ctx.makeImage()
    }

    // MARK: shared stage

    private struct Stage {
        var overlays: [(screen: NSScreen, window: NSPanel, root: CALayer)] = []
        func close() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            overlays.forEach { o in
                o.root.sublayers?.forEach { $0.removeAllAnimations() }
                o.window.orderOut(nil)
            }
            CATransaction.commit()
        }
    }

    private struct Flight {
        let layer: CALayer
        let home: CGPoint       // the window's centre on its screen
        let notch: CGPoint      // where the notch is on that screen
        let distance: CGFloat
    }

    /// One transparent, click-through overlay per screen, just under the notch's own window.
    @MainActor private static func makeStage() -> Stage {
        var stage = Stage()
        for screen in NSScreen.screens {
            let w = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            w.hidesOnDeactivate = false
            w.animationBehavior = .none
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.sharingType = AppSettings.shared.hideFromScreenCapture ? .none : .readOnly
            let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            v.wantsLayer = true
            w.contentView = v
            w.setFrame(screen.frame, display: false)
            stage.overlays.append((screen, w, v.layer!))
        }
        return stage
    }

    /// Puts every snapshot on the stage (back-most first, so z-stacking matches the real screen).
    @MainActor private static func place(_ shots: [Shot], on stage: Stage, visible: Bool) -> [Flight] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        var flights: [Flight] = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for s in shots.sorted(by: { $0.order > $1.order }) {
            let cocoa = CGRect(x: s.frame.minX, y: primaryHeight - s.frame.maxY, width: s.frame.width, height: s.frame.height)
            let center = CGPoint(x: cocoa.midX, y: cocoa.midY)
            guard let o = stage.overlays.first(where: { NSPointInRect(center, $0.screen.frame) }) ?? stage.overlays.first else { continue }
            let local = cocoa.offsetBy(dx: -o.screen.frame.minX, dy: -o.screen.frame.minY)

            let layer = CALayer()
            layer.frame = local
            layer.contents = s.image
            layer.contentsGravity = .resize
            layer.contentsScale = o.screen.backingScaleFactor
            layer.cornerRadius = 10
            layer.cornerCurve = .continuous
            layer.masksToBounds = true
            layer.minificationFilter = .trilinear
            layer.magnificationFilter = .linear
            layer.allowsEdgeAntialiasing = true
            layer.opacity = visible ? 1 : 0
            o.root.addSublayer(layer)

            let notch = CGPoint(x: o.screen.frame.width / 2, y: o.screen.frame.height - 10)
            flights.append(Flight(
                layer: layer,
                home: CGPoint(x: local.midX, y: local.midY),
                notch: notch,
                distance: hypot(notch.x - local.midX, notch.y - local.midY)
            ))
        }
        CATransaction.commit()
        stage.overlays.forEach { $0.window.orderFrontRegardless() }
        return flights
    }

    @MainActor private static func glow(on stage: Stage, delay: CFTimeInterval, length: CFTimeInterval) {
        for o in stage.overlays {
            let g = CAGradientLayer()
            g.type = .radial
            g.colors = [
                NSColor(hex: 0xB6AAFF, alpha: 0.62).cgColor,
                NSColor(hex: 0x7C6CFF, alpha: 0.36).cgColor,
                NSColor(hex: 0x7C6CFF, alpha: 0).cgColor
            ]
            g.locations = [0, 0.45, 1]
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
            g.bounds = CGRect(x: 0, y: 0, width: 640, height: 320)
            g.position = CGPoint(x: o.screen.frame.width / 2, y: o.screen.frame.height)
            g.opacity = 0
            o.root.addSublayer(g)

            let localStart = o.root.convertTime(CACurrentMediaTime(), from: nil) + delay
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 0.92, 1, 0]
            a.keyTimes = [0, 0.22, 0.72, 1]
            a.calculationMode = .cubic
            a.duration = length
            a.beginTime = localStart
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            g.add(a, forKey: "glow")
        }
    }

    /// Graceful magnetic curve from a window's center into the notch lip.
    private static func curve(from a: CGPoint, to b: CGPoint) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: a.x + (b.x - a.x) * 0.22, y: a.y + (b.y - a.y) * 0.88))
        return p
    }

    private static func frames() async { try? await Task.sleep(nanoseconds: 34_000_000) }

    /// Ensures the overlay's static snapshot layers are committed to Core Animation and presented
    /// on screen before underlying real windows begin hiding.
    @MainActor private static func waitForFirstFrame(on stage: Stage) async {
        CATransaction.flush()
        for o in stage.overlays {
            o.window.displayIfNeeded()
        }
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
        await frames()
    }

    // MARK: in: into the notch

    /// Strict flicker-free pipeline:
    /// 1. Render opaque 1:1 snapshots directly over every real window and wait for first frame.
    /// 2. `await onFirstFrameRendered()` to hide/minimize all underlying windows while the
    ///    stationary snapshots seamlessly cover them.
    /// 3. Launch the silky curved suction into the notch once the desktop underneath is clean.
    @MainActor static func play(
        _ shots: [Shot],
        onFirstFrameRendered: (@MainActor () -> Void)? = nil,
        onSwallow: @escaping @MainActor () -> Void
    ) async {
        guard !shots.isEmpty else {
            onFirstFrameRendered?()
            return
        }
        let stage = makeStage()
        let flights = place(shots, on: stage, visible: true).sorted { $0.distance < $1.distance }

        // 1. Present the static opaque cover directly over the real windows.
        await waitForFirstFrame(on: stage)

        // 2. Immediately begin hiding the real windows underneath while launching the silky suction.
        onFirstFrameRendered?()

        // 3. Pull every snapshot up a graceful magnetic curve into the notch (using each layer's local CA timebase).
        let leadIn: CFTimeInterval = 0.05
        let suction = CAMediaTimingFunction(controlPoints: 0.46, 0.0, 0.72, 0.22)
        let smoothFade = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.9, 1.0)
        var last: CFTimeInterval = 0

        for (i, f) in flights.enumerated() {
            let delay = min(Double(i) * stagger, maxStagger)
            last = max(last, delay)
            let localStart = f.layer.convertTime(CACurrentMediaTime(), from: nil) + leadIn + delay

            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = curve(from: f.home, to: f.notch)
            move.timingFunction = suction
            move.calculationMode = .paced

            // Crisp tiny wind-up, then sleek aerodynamic pinch into the notch lip.
            let squash = CAKeyframeAnimation(keyPath: "transform")
            squash.values = [
                CATransform3DIdentity,
                CATransform3DMakeScale(1.015, 1.015, 1),
                CATransform3DMakeScale(0.78, 0.89, 1),
                CATransform3DMakeScale(0.30, 0.46, 1),
                CATransform3DMakeScale(0.02, 0.035, 1)
            ].map { NSValue(caTransform3D: $0) }
            squash.keyTimes = [0, 0.10, 0.38, 0.74, 1]
            squash.calculationMode = .cubic
            squash.timingFunction = suction

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0.90, 0]
            fade.keyTimes = [0, 0.62, 0.86, 1]
            fade.timingFunction = smoothFade

            let round = CABasicAnimation(keyPath: "cornerRadius")
            round.fromValue = 10
            round.toValue = 46
            round.timingFunction = suction

            let group = CAAnimationGroup()
            group.animations = [move, squash, fade, round]
            group.duration = duration
            group.beginTime = localStart
            group.fillMode = .both
            group.isRemovedOnCompletion = false
            f.layer.add(group, forKey: "in")
        }

        let total = leadIn + last + duration
        glow(on: stage, delay: leadIn, length: total + 0.06)

        try? await Task.sleep(nanoseconds: UInt64(max(0, total - 0.08) * 1_000_000_000))
        onSwallow()
        // Wait until both the final window animation AND the notch glow have completely faded to 0.
        try? await Task.sleep(nanoseconds: 220_000_000)
        stage.close()
    }

    // MARK: out: thrown back out of the notch

    /// Throws the snapshots out of the notch to their saved frames. `onLanded` runs as they
    /// settle (bring the real apps back then); the snapshots stay up `hold` seconds more and
    /// dissolve smoothly into the real windows.
    @MainActor static func playOut(
        _ shots: [Shot],
        hold: Double,
        onLaunch: @escaping @MainActor () -> Void,
        onLanded: @escaping @MainActor () -> Void
    ) async {
        guard !shots.isEmpty else { onLaunch(); onLanded(); return }
        let stage = makeStage()
        // Farthest first out of the notch, so the nearest (front-most) land last, on top.
        let flights = place(shots, on: stage, visible: false).sorted { $0.distance > $1.distance }
        await waitForFirstFrame(on: stage)
        onLaunch()

        let leadIn: CFTimeInterval = 0.02
        let spit = CAMediaTimingFunction(controlPoints: 0.18, 0.82, 0.24, 1.0)
        var last: CFTimeInterval = 0

        for (i, f) in flights.enumerated() {
            let delay = min(Double(i) * stagger, maxStagger)
            last = max(last, delay)
            let localStart = f.layer.convertTime(CACurrentMediaTime(), from: nil) + leadIn + delay

            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = curve(from: f.home, to: f.notch).reversedForAnimation(from: f.notch, to: f.home)
            move.timingFunction = spit
            move.calculationMode = .paced

            // Pops out as a sliver, unfurls smoothly, settles crisply into exact frame.
            let grow = CAKeyframeAnimation(keyPath: "transform")
            grow.values = [
                CATransform3DMakeScale(0.025, 0.04, 1),
                CATransform3DMakeScale(0.36, 0.52, 1),
                CATransform3DMakeScale(0.92, 0.96, 1),
                CATransform3DMakeScale(1.012, 1.012, 1),
                CATransform3DIdentity
            ].map { NSValue(caTransform3D: $0) }
            grow.keyTimes = [0, 0.28, 0.62, 0.86, 1]
            grow.calculationMode = .cubic
            grow.timingFunction = spit

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.95, 1, 1]
            fade.keyTimes = [0, 0.14, 0.38, 1]

            let round = CABasicAnimation(keyPath: "cornerRadius")
            round.fromValue = 44
            round.toValue = 10
            round.timingFunction = spit

            let group = CAAnimationGroup()
            group.animations = [move, grow, fade, round]
            group.duration = duration
            group.beginTime = localStart
            group.fillMode = .both
            group.isRemovedOnCompletion = false
            f.layer.add(group, forKey: "out")
        }

        let total = leadIn + last + duration
        glow(on: stage, delay: leadIn, length: total * 0.72)

        try? await Task.sleep(nanoseconds: UInt64(max(0, total - 0.08) * 1_000_000_000))
        onLanded()
        try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))

        // Dissolve smoothly into the real windows underneath.
        CATransaction.begin()
        for o in stage.overlays {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 1
            a.toValue = 0
            a.duration = 0.24
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            a.fillMode = .forwards
            a.isRemovedOnCompletion = false
            o.root.add(a, forKey: "dissolve")
        }
        CATransaction.commit()
        try? await Task.sleep(nanoseconds: 270_000_000)
        stage.close()
    }
}

private extension CGPath {
    /// The same curve as `self` but travelled the other way.
    func reversedForAnimation(from a: CGPoint, to b: CGPoint) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: b.x + (a.x - b.x) * 0.22, y: b.y + (a.y - b.y) * 0.88))
        return p
    }
}
