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
    static let hoverFill = Color.white.opacity(0.085)

    /// Panel surface: pure black where it meets the notch, a hint of violet-black at the bottom.
    static let panelFill = LinearGradient(colors: [.black, .black, Color(hex: 0x0D0B16)], startPoint: .top, endPoint: .bottom)
    /// Cards and tiles: lit from above.
    static let cardGradient = LinearGradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.045)], startPoint: .top, endPoint: .bottom)
    /// Selected row/card fill.
    static let selectionGradient = LinearGradient(colors: [Color(hex: 0x4F8CFF, opacity: 0.26), Color(hex: 0x4F8CFF, opacity: 0.14)], startPoint: .top, endPoint: .bottom)

    // Notch surface
    enum Notch {
        static let earOpen: CGFloat = 10
        static let radiusPeek: CGFloat = 20
        static let radiusOpen: CGFloat = 26
        static let openWidth: CGFloat = 880
        static let openHeight: CGFloat = 540
    }

    // Motion
    enum Motion {
        static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        /// Open from the notch: a fast, lightly damped spring (Dynamic Island-like).
        static var open: Animation { reduce ? .easeInOut(duration: 0.18) : .spring(response: 0.36, dampingFraction: 0.78) }
        /// Close back into the notch: quick and decisive.
        static var close: Animation { reduce ? .easeInOut(duration: 0.18) : .timingCurve(0.4, 0, 0.2, 1, duration: 0.3) }
        static let contentIn = Animation.easeOut(duration: 0.22)
        static let contentOut = Animation.easeOut(duration: 0.1)
        /// Ease-out quint, used for rows and cards.
        static let quint = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.38)
        /// Back-ease pop for badges.
        static let pop = Animation.spring(response: 0.28, dampingFraction: 0.6)
        /// Selection and hover moves: tight and immediate, no wobble, so it keeps up with the pointer.
        static var select: Animation { reduce ? .easeOut(duration: 0.08) : .spring(response: 0.17, dampingFraction: 0.92) }
        /// The notch "breathing in" while the hold gesture is pending.
        static var prime: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.22, dampingFraction: 0.6) }
    }
}

/// Trackpad haptics for the moments that should feel physical. No-ops on a mouse.
@MainActor enum Feel {
    /// Something turned on (collect started, grab finished).
    static func engage() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    /// A small step (an item collected or pasted, a selection snapped).
    static func tick() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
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
            .offset(y: on ? 0 : 10)
            .animation(Theme.Motion.quint.delay(Double(min(index, 8)) * 0.025), value: on)
    }
}

/// Small physical-looking key cap (⌥, ⌘, ↩ …). `lit` presses it down and tints it,
/// so the hint you're using visibly reacts to your keyboard.
struct Keycap: View {
    let label: String
    var size: CGFloat = 20
    var lit = false

    var body: some View {
        Text(label)
            .font(.system(size: size * 0.52, weight: .semibold, design: .rounded))
            .foregroundStyle(lit ? Color.white : Theme.label2)
            .padding(.horizontal, size * 0.28)
            .frame(minWidth: size, minHeight: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(lit ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.10)))
                    .shadow(color: .black.opacity(lit ? 0 : 0.5), radius: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(Color.white.opacity(lit ? 0.3 : 0.12), lineWidth: 0.5)
            )
            .shadow(color: Theme.accent.opacity(lit ? 0.6 : 0), radius: 8)
            .offset(y: lit ? 1 : 0)
            .scaleEffect(lit ? 0.94 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: lit)
    }
}

/// Text with the parts that match the search query picked out in the accent colour.
enum Highlight {
    static func text(_ s: String, query: String) -> Text {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.count >= 1 }
        guard !tokens.isEmpty else { return Text(s) }
        var a = AttributedString(s)
        for t in tokens {
            guard let r = a.range(of: t, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            a[r].foregroundColor = Theme.accentTop
            a[r].backgroundColor = Theme.accent.opacity(0.22)
        }
        return Text(a)
    }
}

/// Loading placeholder: a soft light band sweeping across.
struct Shimmer: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, Color.white.opacity(0.09), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.55)
                .offset(x: phase * g.size.width * 1.4)
        }
        .clipped()
        .allowsHitTesting(false)
        .onAppear {
            guard !Theme.Motion.reduce else { return }
            withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}
