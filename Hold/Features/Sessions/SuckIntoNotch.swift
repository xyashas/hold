import AppKit
import QuartzCore
import ScreenCaptureKit

/// The window-session animations.
///
/// **In** (Save & Clear): snapshots are laid over the screen exactly where the real windows
/// are, the apps are hidden underneath, and each snapshot is drawn up a curved path into the
/// notch: a tiny wind-up, then it narrows and squashes as it speeds toward the lip and fades
/// as it goes in. Nearest windows first, the rest streaming after.
///
/// **Out** (Restore): the same in reverse. Windows are thrown out of the notch, unfurl along
/// the curve and settle into their exact frames; the real apps come back underneath as they
/// land and the snapshots dissolve into them.
enum SuckIntoNotch {
    struct Shot {
        let windowID: CGWindowID
        let image: CGImage
        /// Global, top-left origin (CoreGraphics / ScreenCaptureKit space).
        let frame: CGRect
        /// 0 = frontmost.
        let order: Int
    }

    static let duration: CFTimeInterval = 0.72
    private static let stagger: CFTimeInterval = 0.05
    private static let maxStagger: CFTimeInterval = 0.36

    // MARK: capture

    /// Full-quality snapshots of the given windows, captured in parallel.
    static func capture(_ windows: [WindowInfo]) async -> [Shot] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return [] }
        var order: [CGWindowID: Int] = [:]
        for (i, w) in windows.enumerated() where order[w.id] == nil { order[w.id] = i }
        let targets = content.windows.filter { order[$0.windowID] != nil }
        return await withTaskGroup(of: Shot?.self) { group in
            for w in targets {
                let o = order[w.windowID] ?? 0
                group.addTask { await shot(w, order: o) }
            }
            var out: [Shot] = []
            for await s in group { if let s { out.append(s) } }
            return out
        }
    }

    private static func shot(_ w: SCWindow, order: Int) async -> Shot? {
        let f = w.frame
        guard f.width > 40, f.height > 40 else { return nil }
        let scale = min(2, 1800 / max(f.width, f.height))
        let config = SCStreamConfiguration()
        config.width = max(1, Int(f.width * scale))
        config.height = max(1, Int(f.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        guard let img = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w),
                                                                   configuration: config) else { return nil }
        return Shot(windowID: w.windowID, image: img, frame: f, order: order)
    }

    // MARK: shared stage

    private struct Stage {
        var overlays: [(screen: NSScreen, window: NSPanel, root: CALayer)] = []
        func close() { overlays.forEach { $0.window.orderOut(nil) } }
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
            w.sharingType = .none
            let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            v.wantsLayer = true
            w.contentView = v
            w.setFrame(screen.frame, display: false)
            stage.overlays.append((screen, w, v.layer!))
        }
        return stage
    }

    /// Puts every snapshot on the stage (back-most first, so stacking matches the screen).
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
            layer.allowsEdgeAntialiasing = true
            layer.opacity = visible ? 1 : 0
            o.root.addSublayer(layer)

            let notch = CGPoint(x: o.screen.frame.width / 2, y: o.screen.frame.height - 6)
            flights.append(Flight(layer: layer, home: CGPoint(x: local.midX, y: local.midY), notch: notch,
                                  distance: hypot(notch.x - local.midX, notch.y - local.midY)))
        }
        CATransaction.commit()
        stage.overlays.forEach { $0.window.orderFrontRegardless() }
        return flights
    }

    @MainActor private static func glow(on stage: Stage, from start: CFTimeInterval, length: CFTimeInterval) {
        for o in stage.overlays {
            let g = CAGradientLayer()
            g.type = .radial
            g.colors = [NSColor(hex: 0x7C6CFF, alpha: 0.55).cgColor, NSColor(hex: 0x7C6CFF, alpha: 0).cgColor]
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
            g.bounds = CGRect(x: 0, y: 0, width: 560, height: 280)
            g.position = CGPoint(x: o.screen.frame.width / 2, y: o.screen.frame.height)
            g.opacity = 0
            o.root.addSublayer(g)
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 0.95, 1, 0]
            a.keyTimes = [0, 0.3, 0.75, 1]
            a.calculationMode = .cubic
            a.duration = length
            a.beginTime = start
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            g.add(a, forKey: "glow")
        }
    }

    /// The curve between a window and the notch: rises first, then swings in.
    private static func curve(from a: CGPoint, to b: CGPoint) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: a.x + (b.x - a.x) * 0.18, y: a.y + (b.y - a.y) * 0.9))
        return p
    }

    private static func frames() async { try? await Task.sleep(nanoseconds: 34_000_000) }

    /// Ensures the overlay's initial static snapshot layers have been committed to Core Animation
    /// and presented on screen before underlying real windows are hidden.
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
        // Let WindowServer composite the presented overlay frame (~2 display refreshes at 60Hz)
        // so hiding real windows underneath cannot cause a blank-frame flicker.
        await frames()
    }

    // MARK: in: into the notch

    /// Shows the snapshots immediately, waits until the overlay has rendered its first frame,
    /// invokes `onFirstFrameRendered` (where the caller hides the real windows underneath),
    /// pulls the snapshots into the notch, calls `onSwallow` as the last one goes in, then cleans up.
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
        // Wait for the overlay's first frame to render on screen before hiding real windows.
        await waitForFirstFrame(on: stage)
        onFirstFrameRendered?()

        // Brief beat so the fast-path hide clears the real windows underneath the opaque snapshots
        // before the snapshots begin shrinking and moving toward the notch.
        let start = CACurrentMediaTime() + 0.03
        let suction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.75, 0.25)
        var last: CFTimeInterval = 0
        for (i, f) in flights.enumerated() {
            let delay = min(Double(i) * stagger, maxStagger)
            last = max(last, delay)

            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = curve(from: f.home, to: f.notch)
            move.timingFunction = suction
            move.calculationMode = .paced

            // A tiny wind-up, then it narrows faster than it shortens and pinches into the lip.
            let squash = CAKeyframeAnimation(keyPath: "transform")
            squash.values = [CATransform3DIdentity,
                             CATransform3DMakeScale(1.025, 1.025, 1),
                             CATransform3DMakeScale(0.84, 0.93, 1),
                             CATransform3DMakeScale(0.34, 0.5, 1),
                             CATransform3DMakeScale(0.02, 0.035, 1)].map { NSValue(caTransform3D: $0) }
            squash.keyTimes = [0, 0.1, 0.34, 0.72, 1]
            squash.calculationMode = .cubic
            squash.timingFunction = suction

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0.92, 0]
            fade.keyTimes = [0, 0.62, 0.88, 1]

            let round = CABasicAnimation(keyPath: "cornerRadius")
            round.fromValue = 10
            round.toValue = 48
            round.timingFunction = suction

            let group = CAAnimationGroup()
            group.animations = [move, squash, fade, round]
            group.duration = duration
            group.beginTime = start + delay
            group.fillMode = .both
            group.isRemovedOnCompletion = false
            f.layer.add(group, forKey: "in")
        }
        let total = last + duration
        glow(on: stage, from: start, length: total + 0.3)

        try? await Task.sleep(nanoseconds: UInt64(max(0, total - 0.1) * 1_000_000_000))
        onSwallow()
        try? await Task.sleep(nanoseconds: 200_000_000)
        stage.close()
    }

    // MARK: out: thrown back out of the notch

    /// Throws the snapshots out of the notch to their saved frames. `onLanded` runs as they
    /// settle (bring the real apps back then); the snapshots stay up `hold` seconds more and
    /// dissolve into the real windows.
    @MainActor static func playOut(_ shots: [Shot], hold: Double,
                                   onLaunch: @escaping @MainActor () -> Void,
                                   onLanded: @escaping @MainActor () -> Void) async {
        guard !shots.isEmpty else { onLaunch(); onLanded(); return }
        let stage = makeStage()
        // Farthest first out of the notch, so the nearest (usually the front ones) land last, on top.
        let flights = place(shots, on: stage, visible: false).sorted { $0.distance > $1.distance }
        await frames()
        onLaunch()

        let start = CACurrentMediaTime() + 0.02
        let spit = CAMediaTimingFunction(controlPoints: 0.2, 0.75, 0.25, 1)
        var last: CFTimeInterval = 0
        for (i, f) in flights.enumerated() {
            let delay = min(Double(i) * stagger, maxStagger)
            last = max(last, delay)

            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = curve(from: f.home, to: f.notch).reversedForAnimation(from: f.notch, to: f.home)
            move.timingFunction = spit
            move.calculationMode = .paced

            // Pops out as a sliver, unfurls, overshoots a hair, settles.
            let grow = CAKeyframeAnimation(keyPath: "transform")
            grow.values = [CATransform3DMakeScale(0.02, 0.035, 1),
                           CATransform3DMakeScale(0.34, 0.5, 1),
                           CATransform3DMakeScale(0.9, 0.96, 1),
                           CATransform3DMakeScale(1.018, 1.018, 1),
                           CATransform3DIdentity].map { NSValue(caTransform3D: $0) }
            grow.keyTimes = [0, 0.28, 0.62, 0.86, 1]
            grow.calculationMode = .cubic
            grow.timingFunction = spit

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.95, 1, 1]
            fade.keyTimes = [0, 0.14, 0.4, 1]

            let round = CABasicAnimation(keyPath: "cornerRadius")
            round.fromValue = 48
            round.toValue = 10
            round.timingFunction = spit

            let group = CAAnimationGroup()
            group.animations = [move, grow, fade, round]
            group.duration = duration
            group.beginTime = start + delay
            group.fillMode = .both
            group.isRemovedOnCompletion = false
            f.layer.add(group, forKey: "out")
        }
        let total = last + duration
        glow(on: stage, from: start, length: total * 0.7)

        try? await Task.sleep(nanoseconds: UInt64(max(0, total - 0.06) * 1_000_000_000))
        onLanded()
        try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
        // Dissolve into the real windows.
        for o in stage.overlays {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 1
            a.toValue = 0
            a.duration = 0.28
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            a.fillMode = .forwards
            a.isRemovedOnCompletion = false
            o.root.add(a, forKey: "dissolve")
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        stage.close()
    }
}

private extension CGPath {
    /// The same curve as `self` but travelled the other way.
    func reversedForAnimation(from a: CGPoint, to b: CGPoint) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        // Mirror of curve(from: b, to: a): the control point sits near the notch's height above the window.
        p.addQuadCurve(to: b, control: CGPoint(x: b.x + (a.x - b.x) * 0.18, y: b.y + (a.y - b.y) * 0.9))
        return p
    }
}
