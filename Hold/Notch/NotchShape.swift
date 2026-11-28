import SwiftUI

/// The notch surface: square top, rounded bottom corners, and two concave "ears" at the
/// top that make the panel flow into the bezel like the real notch.
/// `rect.width` includes both ears; the body is `rect.width - 2 * ear` wide.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var ear: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, ear) }
        set { bottomRadius = newValue.first; ear = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        guard w > 1, h > 1 else { return Path() }
        let e = max(0, min(ear, h / 2, w / 4))
        let bodyW = w - 2 * e
        let r = max(0, min(bottomRadius, (h - e), bodyW / 2))
        let k: CGFloat = 0.448 // 1 - 0.552: cubic approximation of a circular corner
        let x0 = rect.minX, y0 = rect.minY, x1 = rect.maxX, y1 = rect.maxY

        var p = Path()
        p.move(to: CGPoint(x: x0, y: y0))
        // left ear (concave)
        p.addCurve(to: CGPoint(x: x0 + e, y: y0 + e),
                   control1: CGPoint(x: x0 + e * (1 - k), y: y0),
                   control2: CGPoint(x: x0 + e, y: y0 + e * k))
        p.addLine(to: CGPoint(x: x0 + e, y: y1 - r))
        // bottom-left corner
        p.addCurve(to: CGPoint(x: x0 + e + r, y: y1),
                   control1: CGPoint(x: x0 + e, y: y1 - r * k),
                   control2: CGPoint(x: x0 + e + r * k, y: y1))
        p.addLine(to: CGPoint(x: x1 - e - r, y: y1))
        // bottom-right corner
        p.addCurve(to: CGPoint(x: x1 - e, y: y1 - r),
                   control1: CGPoint(x: x1 - e - r * k, y: y1),
                   control2: CGPoint(x: x1 - e, y: y1 - r * k))
        p.addLine(to: CGPoint(x: x1 - e, y: y0 + e))
        // right ear (concave)
        p.addCurve(to: CGPoint(x: x1, y: y0),
                   control1: CGPoint(x: x1 - e, y: y0 + e * k),
                   control2: CGPoint(x: x1 - e * (1 - k), y: y0))
        p.closeSubpath()
        return p
    }
}
