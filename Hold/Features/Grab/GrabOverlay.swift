import AppKit
import QuartzCore

/// A borderless, click-catching window over one whole screen while Grab is choosing an area.
/// Like the notch panel it never activates Hold, and it's left out of screen captures.
final class GrabOverlayWindow: NSPanel {
    let selection: GrabSelectionView
    let displayID: CGDirectDisplayID

    init(screen: NSScreen) {
        let frame = screen.frame
        selection = GrabSelectionView(frame: NSRect(origin: .zero, size: frame.size))
        displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ?? CGMainDisplayID()
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = AppSettings.shared.hideFromScreenCapture ? .none : .readOnly
        contentView = selection
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Draws the dimmed screen with a clear "hole" where you drag, plus marching-ants edges,
/// corner brackets, a live size label, and the laser-scan/success animations after release.
///
/// Drag to select · hold space to move the box · shift for a square · esc to cancel.
final class GrabSelectionView: NSView {
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private let dim = CAShapeLayer()
    private let ants = CAShapeLayer()
    private let glow = CAShapeLayer()
    private let corners = CAShapeLayer()
    private let scanClip = CALayer()
    private let scanBand = CAGradientLayer()
    private let scanLaser = CALayer()
    private let flash = CAShapeLayer()
    private let guides = CAShapeLayer()
    private let reticle = CAShapeLayer()
    private let sizePill = Pill()
    private let hintPill = Pill()

    private var anchor: CGPoint?
    private var current: CGPoint = .zero
    private var spaceDown = false
    private var lastDrag: CGPoint = .zero
    private var locked = false
    private(set) var selectionRect: CGRect = .zero

    private static let accent = NSColor.white
    private static let accentTop = NSColor.white.withAlphaComponent(0.92)
    private static let success = NSColor(hex: 0x30D158)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let root = layer else { return }

        dim.fillColor = NSColor.black.withAlphaComponent(0.38).cgColor
        dim.fillRule = .evenOdd
        root.addSublayer(dim)

        glow.fillColor = nil
        glow.strokeColor = NSColor.white.withAlphaComponent(0.82).cgColor
        glow.lineWidth = 1.25
        glow.shadowColor = NSColor.black.cgColor
        glow.shadowRadius = 6
        glow.shadowOpacity = 0.55
        glow.shadowOffset = .zero
        root.addSublayer(glow)

        ants.fillColor = nil
        ants.strokeColor = NSColor.white.withAlphaComponent(0.65).cgColor
        ants.lineWidth = 0.75
        ants.lineDashPattern = [5, 4]
        root.addSublayer(ants)
        let march = CABasicAnimation(keyPath: "lineDashPhase")
        march.fromValue = 0
        march.toValue = -9
        march.duration = 0.55
        march.repeatCount = .infinity
        ants.add(march, forKey: "march")

        corners.fillColor = nil
        corners.strokeColor = NSColor.white.cgColor
        corners.lineWidth = 2.75
        corners.lineCap = .round
        corners.lineJoin = .round
        corners.shadowColor = NSColor.black.cgColor
        corners.shadowRadius = 4
        corners.shadowOpacity = 0.65
        corners.shadowOffset = .zero
        root.addSublayer(corners)

        scanClip.masksToBounds = true
        scanClip.cornerRadius = 8
        scanClip.opacity = 0
        scanBand.colors = [
            NSColor.white.withAlphaComponent(0).cgColor,
            NSColor.white.withAlphaComponent(0.14).cgColor,
            NSColor.white.withAlphaComponent(0.32).cgColor,
            NSColor.white.withAlphaComponent(0).cgColor
        ]
        scanBand.locations = [0, 0.45, 0.85, 1]
        scanBand.startPoint = CGPoint(x: 0.5, y: 0)
        scanBand.endPoint = CGPoint(x: 0.5, y: 1)
        scanLaser.backgroundColor = NSColor.white.withAlphaComponent(0.92).cgColor
        scanLaser.shadowColor = NSColor.white.cgColor
        scanLaser.shadowRadius = 4
        scanLaser.shadowOpacity = 0.75
        scanLaser.shadowOffset = .zero
        scanBand.addSublayer(scanLaser)
        scanClip.addSublayer(scanBand)
        root.addSublayer(scanClip)

        flash.fillColor = Self.success.withAlphaComponent(0.20).cgColor
        flash.strokeColor = Self.success.cgColor
        flash.lineWidth = 2
        flash.opacity = 0
        root.addSublayer(flash)

        guides.fillColor = nil
        guides.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
        guides.lineWidth = 0.75
        guides.lineDashPattern = [3, 4]
        root.addSublayer(guides)

        reticle.fillColor = NSColor.white.withAlphaComponent(0.92).cgColor
        reticle.shadowColor = NSColor.black.cgColor
        reticle.shadowRadius = 3
        reticle.shadowOpacity = 0.65
        reticle.shadowOffset = .zero
        root.addSublayer(reticle)

        for pill in [sizePill, hintPill] { addSubview(pill) }
        hintPill.set(
            symbol: "text.viewfinder",
            text: "Drag over any text or QR code",
            keys: ["space", "shift", "esc"],
            keyLabels: ["move", "square", "cancel"]
        )
        sizePill.set(text: "", keys: [], keyLabels: [], monospace: true)
        sizePill.isHidden = true

        root.opacity = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.16
        root.add(fade, forKey: "in")
        root.opacity = 1

        redraw()
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        let s = hintPill.fittingSize
        hintPill.frame = NSRect(x: (bounds.width - s.width) / 2, y: bounds.height - s.height - 64, width: s.width, height: s.height)
        redraw()
    }

    // MARK: cursor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
        drawGuides(at: convert(event.locationInWindow, from: nil))
    }

    /// Hairline crosshair + glowing precision center dot across the screen.
    private func drawGuides(at p: CGPoint?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let p, anchor == nil, !locked {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: p.y.rounded() + 0.5)); path.addLine(to: CGPoint(x: bounds.width, y: p.y.rounded() + 0.5))
            path.move(to: CGPoint(x: p.x.rounded() + 0.5, y: 0)); path.addLine(to: CGPoint(x: p.x.rounded() + 0.5, y: bounds.height))
            guides.path = path
            reticle.path = CGPath(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5), transform: nil)
        } else {
            guides.path = nil
            reticle.path = nil
        }
        CATransaction.commit()
    }

    // MARK: mouse + keys

    override func mouseDown(with event: NSEvent) {
        guard !locked else { return }
        NSCursor.crosshair.set()
        let p = convert(event.locationInWindow, from: nil)
        anchor = p
        current = p
        lastDrag = p
        drawGuides(at: nil)
        fadeHint(out: true)
        redraw()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !locked, var a = anchor else { return }
        var p = convert(event.locationInWindow, from: nil)
        if spaceDown {
            // Move the whole box instead of resizing it.
            let dx = p.x - lastDrag.x, dy = p.y - lastDrag.y
            a.x += dx; a.y += dy
            anchor = a
            current.x += dx; current.y += dy
        } else {
            if event.modifierFlags.contains(.shift) {
                let side = max(abs(p.x - a.x), abs(p.y - a.y))
                p = CGPoint(x: a.x + (p.x >= a.x ? side : -side), y: a.y + (p.y >= a.y ? side : -side))
            }
            current = p
        }
        lastDrag = convert(event.locationInWindow, from: nil)
        redraw()
    }

    override func mouseUp(with event: NSEvent) {
        guard !locked, anchor != nil else { return }
        anchor = nil
        let r = selectionRect
        if r.width < 6 || r.height < 6 {
            // A click without a drag: start over rather than grabbing a sliver.
            selectionRect = .zero
            fadeHint(out: false)
            redraw()
            return
        }
        locked = true
        onSelect?(r)
    }

    override func rightMouseDown(with event: NSEvent) { onCancel?() }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onCancel?()            // esc
        case 49: spaceDown = true       // space
        default: super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { spaceDown = false } else { super.keyUp(with: event) }
    }

    // MARK: after release

    /// A luminous dual-layer laser beam sweeps through the box while OCR reads the pixels.
    func beginScan() {
        let r = selectionRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scanClip.frame = r
        let band = max(44, r.height * 0.45)
        scanBand.frame = CGRect(x: 0, y: -band, width: r.width, height: band)
        scanLaser.frame = CGRect(x: 0, y: band - 2, width: r.width, height: 2)
        CATransaction.commit()
        sizePill.isHidden = true

        scanClip.opacity = 1
        let sweep = CABasicAnimation(keyPath: "position.y")
        sweep.fromValue = -band / 2
        sweep.toValue = r.height + band / 2
        sweep.duration = 0.65
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sweep.repeatCount = .infinity
        scanBand.add(sweep, forKey: "sweep")

        let breathe = CABasicAnimation(keyPath: "shadowRadius")
        breathe.fromValue = 12
        breathe.toValue = 26
        breathe.duration = 0.42
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        glow.add(breathe, forKey: "breathe")
    }

    /// Emerald flash for success, a crisp horizontal shake for "no text here".
    func finish(success: Bool) {
        scanBand.removeAllAnimations()
        glow.removeAnimation(forKey: "breathe")
        scanClip.opacity = 0
        if success {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            flash.path = Self.rounded(selectionRect)
            CATransaction.commit()
            glow.strokeColor = Self.success.cgColor
            glow.shadowColor = Self.success.cgColor
            corners.strokeColor = Self.success.cgColor
            corners.shadowColor = Self.success.cgColor
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.values = [0, 1, 0]
            pulse.keyTimes = [0, 0.22, 1]
            pulse.duration = 0.48
            flash.add(pulse, forKey: "flash")
        } else {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = [0, -9, 8, -5, 3, 0]
            shake.duration = 0.38
            for l in [glow, ants, corners] { l.add(shake, forKey: "shake") }
        }
    }

    // MARK: drawing

    private func redraw() {
        if let a = anchor {
            selectionRect = CGRect(x: min(a.x, current.x), y: min(a.y, current.y),
                                   width: abs(current.x - a.x), height: abs(current.y - a.y)).integral
        }
        let r = selectionRect
        let has = r.width > 0 && r.height > 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let hole = CGMutablePath()
        hole.addRect(bounds)
        if has { hole.addPath(Self.rounded(r)) }
        dim.path = hole
        let edge = has ? Self.rounded(r) : nil
        ants.path = edge
        glow.path = edge
        corners.path = has ? Self.brackets(r) : nil
        CATransaction.commit()

        if has, anchor != nil {
            sizePill.isHidden = false
            sizePill.set(text: "\(Int(r.width)) × \(Int(r.height))", keys: [], keyLabels: [], monospace: true)
            let s = sizePill.fittingSize
            var x = r.maxX - s.width
            var y = r.minY - s.height - 10
            if y < 8 { y = r.minY + 10 }
            x = min(max(8, x), bounds.width - s.width - 8)
            if r.width < s.width + 20 { y = r.minY - s.height - 10 < 8 ? r.maxY + 10 : y }
            sizePill.frame = NSRect(x: x, y: y, width: s.width, height: s.height)
        } else {
            sizePill.isHidden = true
        }
    }

    /// Rounded box path. CoreGraphics traps if the radius exceeds half a side, so clamp it.
    private static func rounded(_ r: CGRect) -> CGPath {
        let k = max(0, min(8, r.width / 2 - 0.01, r.height / 2 - 0.01))
        return CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)
    }

    /// Four rounded L-shaped corner marks just outside the box.
    private static func brackets(_ r: CGRect) -> CGPath {
        let len = min(18, r.width / 3, r.height / 3)
        let o: CGFloat = 1.5
        let x0 = r.minX - o, x1 = r.maxX + o, y0 = r.minY - o, y1 = r.maxY + o
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x0, y: y1 - len)); p.addLine(to: CGPoint(x: x0, y: y1)); p.addLine(to: CGPoint(x: x0 + len, y: y1))
        p.move(to: CGPoint(x: x1 - len, y: y1)); p.addLine(to: CGPoint(x: x1, y: y1)); p.addLine(to: CGPoint(x: x1, y: y1 - len))
        p.move(to: CGPoint(x: x1, y: y0 + len)); p.addLine(to: CGPoint(x: x1, y: y0)); p.addLine(to: CGPoint(x: x1 - len, y: y0))
        p.move(to: CGPoint(x: x0 + len, y: y0)); p.addLine(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x0, y: y0 + len))
        return p
    }

    private func fadeHint(out: Bool) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            hintPill.animator().alphaValue = out ? 0 : 1
        }
    }
}

/// Matte hardware pill used for the top hint and live pixel dimensions.
private final class Pill: NSView {
    private let stack = NSStackView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.92).cgColor
        layer?.cornerRadius = 15
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.75
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.65
        layer?.shadowRadius = 16
        layer?.shadowOffset = CGSize(width: 0, height: -6)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func set(symbol: String? = nil, text: String, keys: [String], keyLabels: [String], monospace: Bool = false) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let iv = NSImageView(image: img)
            iv.contentTintColor = NSColor.white.withAlphaComponent(0.9)
            iv.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
            stack.addArrangedSubview(iv)
        }
        if !text.isEmpty {
            stack.addArrangedSubview(Self.label(text, size: 12.5, weight: .semibold, color: NSColor.white.withAlphaComponent(0.95), monospace: monospace))
        }
        for (k, l) in zip(keys, keyLabels) {
            stack.addArrangedSubview(Self.keycap(k))
            stack.addArrangedSubview(Self.label(l, size: 11.5, weight: .medium, color: NSColor.white.withAlphaComponent(0.55)))
        }
        layoutSubtreeIfNeeded()
    }

    private static func label(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, monospace: Bool = false) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = monospace ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        f.textColor = color
        return f
    }

    private static func keycap(_ s: String) -> NSView {
        let f = label(s, size: 10.5, weight: .semibold, color: NSColor.white.withAlphaComponent(0.82))
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.11).cgColor
        box.layer?.cornerRadius = 5.5
        box.layer?.borderWidth = 0.6
        box.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        f.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(f)
        NSLayoutConstraint.activate([
            f.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 6),
            f.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6),
            f.topAnchor.constraint(equalTo: box.topAnchor, constant: 2),
            f.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -2),
        ])
        return box
    }
}
