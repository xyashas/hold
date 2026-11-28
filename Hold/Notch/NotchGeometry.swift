import AppKit

/// Where the notch is, in global AppKit coordinates (origin bottom-left).
/// Screens without a notch get a virtual 200 × menu-bar-height notch at the top centre.
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var notchRect: CGRect
    var hasNotch: Bool

    var notchSize: CGSize { notchRect.size }
    var collapsedRadius: CGFloat { hasNotch ? 9 : 10 }

    /// The screen under the mouse, so Hold opens where you're working.
    @MainActor static func current() -> NotchGeometry {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return fallback }
        return make(for: screen)
    }

    /// The built-in notched screen if there is one (used for the hot zone).
    @MainActor static func primary() -> NotchGeometry {
        if let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) { return make(for: s) }
        if let s = NSScreen.main { return make(for: s) }
        return fallback
    }

    @MainActor static func make(for screen: NSScreen) -> NotchGeometry {
        let f = screen.frame
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let w = f.width - left.width - right.width
            let h = screen.safeAreaInsets.top
            if w > 40 {
                return NotchGeometry(screenFrame: f,
                                     notchRect: CGRect(x: f.minX + left.width, y: f.maxY - h, width: w, height: h),
                                     hasNotch: true)
            }
        }
        let w: CGFloat = 200
        let h = max(NSStatusBar.system.thickness, 24)
        return NotchGeometry(screenFrame: f, notchRect: CGRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h), hasNotch: false)
    }

    private static let fallback = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                                notchRect: CGRect(x: 656, y: 950, width: 200, height: 32),
                                                hasNotch: false)
}
