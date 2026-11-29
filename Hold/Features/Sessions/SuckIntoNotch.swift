import AppKit
import QuartzCore
import ScreenCaptureKit

/// "Save & Clear Desktop": every window gets pulled up into the notch.
///
/// Snapshots of the windows are laid over the screen exactly where the real ones are, so the
/// moment the apps are hidden underneath nothing visibly changes. Then each snapshot is
/// drawn up a curved path into the notch: it squashes and narrows, speeds up as it
/// approaches (suction, not a slide), and fades out at the lip. Nearest windows go first and
/// the rest stream in after them.
enum SuckIntoNotch {
    struct Shot {
        let image: CGImage
        /// Global, top-left origin (CoreGraphics / ScreenCaptureKit space).
        let frame: CGRect
        /// 0 = frontmost.
        let order: Int
    }

    // MARK: capture

    /// Full-quality snapshots of the given windows, captured in parallel.
    static func capture(_ windows: [WindowInfo]) async -> [Shot] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return [] }
        let order = Dictionary(windows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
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
        let scale = min(2, 1600 / max(f.width, f.height))
        let config = SCStreamConfiguration()
        config.width = max(1, Int(f.width * scale))
        config.height = max(1, Int(f.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        guard let img = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w),
                                                                   configuration: config) else { return nil }
        return Shot(image: img, frame: f, order: order)
    }

    // MARK: playback

    static let duration: CFTimeInterval = 0.62

    /// Puts the snapshots on screen immediately (call before hiding the apps), animates them
    /// into the notch, calls `onSwallow` as the last one goes in, and cleans up.
    /// Returns when the animation has finished.
    @MainActor static func play(_ shots: [Shot], onSwallow: @escaping @MainActor () -> Void) async {
        guard !shots.isEmpty, let primaryHeight = NSScreen.screens.first?.frame.height else { return }

        // One transparent overlay per screen, just under the notch's own window.
        var overlays: [(screen: NSScreen, window: NSPanel, root: CALayer)] = []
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
            overlays.append((screen, w, v.layer!))
        }

        struct Flight { let layer: CALayer; let start: CGPoint; let target: CGPoint; let distance: CGFloat; let root: CALayer }
        var flights: [Flight] = []

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Back-most first so the frontmost window sits on top, as it does on screen.
        for s in shots.sorted(by: { $0.order > $1.order }) {
            let cocoa = CGRect(x: s.frame.minX, y: primaryHeight - s.frame.maxY, width: s.frame.width, height: s.frame.height)
            let center = CGPoint(x: cocoa.midX, y: cocoa.midY)
            guard let o = overlays.first(where: { NSPointInRect(center, $0.screen.frame) }) ?? overlays.first else { continue }
            let local = cocoa.offsetBy(dx: -o.screen.frame.minX, dy: -o.screen.frame.minY)

            let layer = CALayer()
            layer.frame = local
            layer.contents = s.image
            layer.contentsGravity = .resize
            layer.cornerRadius = 10
            layer.cornerCurve = .continuous
            layer.masksToBounds = true
            layer.minificationFilter = .trilinear
            o.root.addSublayer(layer)

            // Into the notch: top centre of that screen, just under the bezel.
            let target = CGPoint(x: o.screen.frame.width / 2, y: o.screen.frame.height - 6)
            flights.append(Flight(layer: layer, start: CGPoint(x: local.midX, y: local.midY), target: target,
                                  distance: hypot(target.x - local.midX, target.y - local.midY), root: o.root))
        }
        CATransaction.commit()
        overlays.forEach { $0.window.orderFrontRegardless() }

        // A soft glow at each notch that swells while windows pour in.
        for o in overlays {
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.colors = [NSColor(hex: 0x7C6CFF, alpha: 0.55).cgColor, NSColor(hex: 0x7C6CFF, alpha: 0).cgColor]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            glow.bounds = CGRect(x: 0, y: 0, width: 520, height: 260)
            glow.position = CGPoint(x: o.screen.frame.width / 2, y: o.screen.frame.height)
            glow.opacity = 0
            o.root.addSublayer(glow)
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 0.9, 1, 0]
            a.keyTimes = [0, 0.35, 0.8, 1]
            a.duration = duration + 0.45
            a.beginTime = CACurrentMediaTime() + 0.05
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            glow.add(a, forKey: "glow")
        }

        // Nearest first, then the rest stream in.
        flights.sort { $0.distance < $1.distance }
        let now = CACurrentMediaTime() + 0.04
        let suction = CAMediaTimingFunction(controlPoints: 0.55, 0, 0.8, 0.3)
        var last: CFTimeInterval = 0
        for (i, f) in flights.enumerated() {
            let delay = min(Double(i) * 0.045, 0.32)
            last = max(last, delay)

            // Up first, then curving in: a pull, not a straight slide.
            let path = CGMutablePath()
            path.move(to: f.start)
            path.addQuadCurve(to: f.target, control: CGPoint(x: f.start.x + (f.target.x - f.start.x) * 0.18,
                                                             y: f.start.y + (f.target.y - f.start.y) * 0.9))
            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = path
            move.timingFunction = suction

            // Genie-ish squash: narrows faster than it shortens, then collapses into the lip.
            let squash = CAKeyframeAnimation(keyPath: "transform")
            squash.values = [CATransform3DIdentity,
                             CATransform3DMakeScale(0.84, 0.93, 1),
                             CATransform3DMakeScale(0.36, 0.52, 1),
                             CATransform3DMakeScale(0.025, 0.04, 1)].map { NSValue(caTransform3D: $0) }
            squash.keyTimes = [0, 0.28, 0.68, 1]
            squash.timingFunction = suction

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0.9, 0]
            fade.keyTimes = [0, 0.6, 0.86, 1]

            let round = CABasicAnimation(keyPath: "cornerRadius")
            round.fromValue = 10
            round.toValue = 40
            round.timingFunction = suction

            let group = CAAnimationGroup()
            group.animations = [move, squash, fade, round]
            group.duration = duration
            group.beginTime = now + delay
            group.fillMode = .both
            group.isRemovedOnCompletion = false
            f.layer.add(group, forKey: "suck")
        }

        let total = last + duration
        // The notch gulps as the last window goes in.
        try? await Task.sleep(nanoseconds: UInt64(max(0, total - 0.12) * 1_000_000_000))
        onSwallow()
        try? await Task.sleep(nanoseconds: 180_000_000)
        overlays.forEach { $0.window.orderOut(nil) }
    }
}
