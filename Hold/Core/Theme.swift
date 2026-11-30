// CONTRACT FILE — owned by Claude. The only place colours and motion values live.
// Sizes are the launch film's 1080p pixel values converted to real points (×0.75).
import SwiftUI

enum Theme {
    // Colour
    static let accent = Color(hex: 0x7C6CFF)
    static let accentTop = Color(hex: 0xB6AAFF)
    static let accentBottom = Color(hex: 0x5B3FF2)
    static let accentGradient = LinearGradient(colors: [accentTop, accent, accentBottom], startPoint: .top, endPoint: .bottom)
    /// Hold's signature keyword gradient (#b6aaff → #d79bff → #ff9bcf → #ffc29b).
    static let brandGradient = LinearGradient(
        colors: [Color(hex: 0xB6AAFF), Color(hex: 0xD79BFF), Color(hex: 0xFF9BCF), Color(hex: 0xFFC29B)],
        startPoint: .leading,
        endPoint: .trailing
    )
    static let selection = Color(hex: 0x6D8CFF)
    static let success = Color(hex: 0x34C759)
    static let successGradient = LinearGradient(colors: [Color(hex: 0x45E57C), Color(hex: 0x24B854)], startPoint: .top, endPoint: .bottom)
    static let warning = Color(hex: 0xFFCC00)
    static let danger = Color(hex: 0xFF453A)
    static let highlight = Color(hex: 0xFFD60A)

    static let label1 = Color.white.opacity(0.96)
    static let label2 = Color.white.opacity(0.64)
    static let label3 = Color.white.opacity(0.38)

    static let cardFill = Color.white.opacity(0.06)
    static let fieldFill = Color.white.opacity(0.075)
    static let tabFill = Color.white.opacity(0.10)
    static let separator = Color.white.opacity(0.085)
    static let hoverFill = Color.white.opacity(0.095)

    /// Panel surface: pure OLED black where it meets the notch, velvety violet-black toward the bottom.
    static let panelFill = LinearGradient(
        colors: [.black, Color(hex: 0x05040A), Color(hex: 0x0E0B1A)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Elevated floating surfaces (preview sheet, modals, settings cards).
    static let surfaceElevated = LinearGradient(
        colors: [Color(hex: 0x1B1928), Color(hex: 0x100F19)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Cards and tiles: gently lit from above.
    static let cardGradient = LinearGradient(
        colors: [Color.white.opacity(0.088), Color.white.opacity(0.042)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Hovered glass pill fill.
    static let cardHoverGradient = LinearGradient(
        colors: [Color.white.opacity(0.14), Color.white.opacity(0.075)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Selected row/card fill with subtle blue-violet luminescence.
    static let selectionGradient = LinearGradient(
        colors: [Color(hex: 0x6D8CFF, opacity: 0.28), Color(hex: 0x7C6CFF, opacity: 0.14)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Specular hairline border catching soft top light.
    static let specularBorder = LinearGradient(
        colors: [Color.white.opacity(0.18), Color.white.opacity(0.05)],
        startPoint: .top,
        endPoint: .bottom
    )

    // Notch surface
    enum Notch {
        static let earOpen: CGFloat = 12
        static let radiusPeek: CGFloat = 22
        static let radiusOpen: CGFloat = 30
        static let openWidth: CGFloat = 900
        static let openHeight: CGFloat = 556
    }

    // Motion
    enum Motion {
        static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        /// Open from the notch: a fast, lightly damped spring (Dynamic Island-like).
        static var open: Animation { reduce ? .easeInOut(duration: 0.18) : .spring(response: 0.36, dampingFraction: 0.78) }
        /// Close back into the notch: quick and decisive.
        static var close: Animation { reduce ? .easeInOut(duration: 0.18) : .timingCurve(0.4, 0, 0.2, 1, duration: 0.28) }
        static let contentIn = Animation.easeOut(duration: 0.22)
        static let contentOut = Animation.easeOut(duration: 0.1)
        /// Ease-out quint, used for rows and cards.
        static let quint = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)
        /// Back-ease pop for badges and confirmations.
        static let pop = Animation.spring(response: 0.28, dampingFraction: 0.62)
        /// Selection and hover moves: tight and immediate, no wobble, so it keeps up with the pointer.
        static var select: Animation { reduce ? .easeOut(duration: 0.08) : .spring(response: 0.17, dampingFraction: 0.92) }
        /// The notch "breathing in" while the hold gesture is pending.
        static var prime: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.22, dampingFraction: 0.62) }
    }
}

/// Trackpad haptics for the moments that should feel physical. No-ops on a mouse.
@MainActor enum Feel {
    /// Something turned on (collect started, grab finished, session saved).
    static func engage() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    /// A crisp tactile step (an item collected, copied, pasted, or snapped).
    static func tick() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    /// A whisper-light confirmation (button hover-click or secondary toggle).
    static func soft() { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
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

/// Small sculpted physical-looking key cap (⌥, ⌘, ↩ …). `lit` presses it down and tints it,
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
                    .fill(
                        lit
                            ? AnyShapeStyle(Theme.accentGradient)
                            : AnyShapeStyle(LinearGradient(
                                colors: [Color.white.opacity(0.13), Color.white.opacity(0.075)],
                                startPoint: .top,
                                endPoint: .bottom
                            ))
                    )
                    .shadow(color: .black.opacity(lit ? 0 : 0.6), radius: 0, y: 1.5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(
                        lit
                            ? AnyShapeStyle(Color.white.opacity(0.36))
                            : AnyShapeStyle(LinearGradient(
                                colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            )),
                        lineWidth: 0.65
                    )
            )
            .shadow(color: Theme.accent.opacity(lit ? 0.65 : 0), radius: 8)
            .offset(y: lit ? 1 : 0)
            .scaleEffect(lit ? 0.94 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: lit)
    }
}

/// Compact tactile icon button used on cards, rows, and overlays so actions are effortless
/// without memorizing shortcuts.
struct IconActionButton: View {
    let symbol: String
    var help: String = ""
    var tint: Color = Theme.label1
    var hoverFill: Color = Color.white.opacity(0.16)
    var hoverTint: Color = .white
    var active: Bool = false
    var size: CGFloat = 24
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(active ? Theme.accentTop : (hovering ? hoverTint : tint))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(hovering ? hoverFill : (active ? Theme.accent.opacity(0.18) : Color.white.opacity(0.08)))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            hovering
                                ? Color.white.opacity(0.24)
                                : (active ? Theme.accent.opacity(0.4) : Color.white.opacity(0.1)),
                            lineWidth: 0.75
                        )
                )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .help(help)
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
            a[r].backgroundColor = Theme.accent.opacity(0.25)
        }
        return Text(a)
    }
}

/// Loading placeholder: a soft light band sweeping across.
struct Shimmer: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { g in
            LinearGradient(
                colors: [.clear, Theme.accentTop.opacity(0.08), Color.white.opacity(0.11), Theme.accentTop.opacity(0.08), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: g.size.width * 0.65)
            .offset(x: phase * g.size.width * 1.45)
        }
        .clipped()
        .allowsHitTesting(false)
        .onAppear {
            guard !Theme.Motion.reduce else { return }
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}
