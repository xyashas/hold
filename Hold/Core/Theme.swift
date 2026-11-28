// CONTRACT FILE — owned by Claude. The only place colours and motion values live.
// Sizes are the launch film's 1080p pixel values converted to real points (×0.75).
import SwiftUI

enum Theme {
    // Colour
    static let accent = Color(hex: 0x7C6CFF)
    static let accentTop = Color(hex: 0xA596FF)
    static let accentBottom = Color(hex: 0x5A3FF0)
    static let accentGradient = LinearGradient(colors: [accentTop, accentBottom], startPoint: .top, endPoint: .bottom)
    static let selection = Color(hex: 0x4F8CFF)
    static let success = Color(hex: 0x34C759)
    static let warning = Color(hex: 0xFFCC00)
    static let danger = Color(hex: 0xFF453A)
    static let highlight = Color(hex: 0xFFD60A)

    static let label1 = Color.white.opacity(0.96)
    static let label2 = Color.white.opacity(0.62)
    static let label3 = Color.white.opacity(0.36)

    static let cardFill = Color.white.opacity(0.06)
    static let fieldFill = Color.white.opacity(0.075)
    static let tabFill = Color.white.opacity(0.10)
    static let separator = Color.white.opacity(0.09)

    // Notch surface
    enum Notch {
        static let earOpen: CGFloat = 10
        static let radiusPeek: CGFloat = 20
        static let radiusOpen: CGFloat = 26
        static let openWidth: CGFloat = 840
        static let openHeight: CGFloat = 500
    }

    // Motion
    enum Motion {
        static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        /// Open from the notch: spring(response 0.45, damping 0.72).
        static var open: Animation { reduce ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.72) }
        /// Close back into the notch.
        static var close: Animation { reduce ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.45) }
        static let contentIn = Animation.easeOut(duration: 0.32)
        static let contentOut = Animation.easeOut(duration: 0.14)
        /// Ease-out quint, used for rows and cards.
        static let quint = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.5)
        /// Back-ease pop for badges.
        static let pop = Animation.spring(response: 0.32, dampingFraction: 0.55)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Rows and cards rise in with a stagger when the panel content appears.
struct StaggerIn: ViewModifier {
    let index: Int
    let on: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 18)
            .animation(Theme.Motion.quint.delay(Double(min(index, 10)) * 0.045), value: on)
    }
}

/// Small physical-looking key cap (⌥, ⌘, ↩ …).
struct Keycap: View {
    let label: String
    var size: CGFloat = 20

    var body: some View {
        Text(label)
            .font(.system(size: size * 0.52, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.label2)
            .padding(.horizontal, size * 0.28)
            .frame(minWidth: size, minHeight: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .shadow(color: .black.opacity(0.5), radius: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
            )
    }
}
