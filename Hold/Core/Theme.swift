// Hold Design System — Cupertino Hardware Monochrome.
// Pure OLED #000000 notch housing, matte graphite surfaces, crisp 0.5pt hairlines,
// pure-white tactile primary actions, and semantic macOS system colours only where functional.
import SwiftUI

enum Theme {
    // MARK: - Core Achromatic Hardware Palette

    /// Pure pitch black that fuses invisibly into the MacBook Pro physical notch bezel.
    static let hardwareBlack = Color.black
    /// Primary elevated card surface inside the notch (Apple matte graphite).
    static let surface1 = Color(hex: 0x131315)
    /// Hovered / secondary control surface.
    static let surface2 = Color(hex: 0x1C1C1F)
    /// Pressed / prominent neutral surface.
    static let surface3 = Color(hex: 0x26262A)
    /// Floating hardware satellite orb fill.
    static let orbFill = Color(hex: 0x050506)

    /// Primary tactile action fill (pure Apple hardware white, paired with `primaryLabel`).
    static let primaryFill = Color.white
    static let primaryLabel = Color.black

    /// Precision optical hairlines.
    static let hairline = Color.white.opacity(0.085)
    static let hairlineHover = Color.white.opacity(0.18)
    static let hairlineSelected = Color.white.opacity(0.78)

    // MARK: - Semantic macOS System Colours (strictly functional, never decorative glow)

    static let systemBlue = Color(hex: 0x0A84FF)
    static let success = Color(hex: 0x30D158)
    static let successGradient = LinearGradient(colors: [Color(hex: 0x34D860), Color(hex: 0x28BD4F)], startPoint: .top, endPoint: .bottom)
    static let warning = Color(hex: 0xFFD60A)
    static let danger = Color(hex: 0xFF453A)
    static let highlight = Color(hex: 0xFFD60A)

    // MARK: - Legacy-Compatible Neutralised Tokens (zero purple SaaS glow)

    static let accent = Color.white
    static let accentTop = Color.white.opacity(0.92)
    static let accentBottom = Color.white.opacity(0.78)
    static let accentGradient = LinearGradient(colors: [Color.white, Color(hex: 0xEBEBF0)], startPoint: .top, endPoint: .bottom)
    static let brandGradient = LinearGradient(colors: [Color.white, Color.white.opacity(0.82)], startPoint: .top, endPoint: .bottom)
    static let selection = Color.white.opacity(0.85)

    // MARK: - Typography Ink Hierarchy (Apple SF Pro dark-mode contrast ratios)

    static let label1 = Color.white.opacity(0.95)
    static let label2 = Color.white.opacity(0.58)
    static let label3 = Color.white.opacity(0.34)

    static let cardFill = Color(hex: 0x131315)
    static let fieldFill = Color(hex: 0x141416)
    static let tabFill = Color.white.opacity(0.08)
    static let separator = Color.white.opacity(0.08)
    static let hoverFill = Color(hex: 0x1E1E22)

    /// Notch panel surface: 100% pure hardware OLED black.
    static let panelFill = LinearGradient(
        colors: [.black, .black],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Standalone native macOS window backdrop (Settings / Onboarding): deep charcoal black.
    static let windowFill = Color(hex: 0x0C0C0E)

    /// Elevated floating surfaces (Space-bar preview sheet, zoomed capture).
    static let surfaceElevated = LinearGradient(
        colors: [Color(hex: 0x18181B), Color(hex: 0x111113)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Matte neutral control fill.
    static let cardGradient = LinearGradient(
        colors: [Color.white.opacity(0.085), Color.white.opacity(0.055)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Hovered matte control fill.
    static let cardHoverGradient = LinearGradient(
        colors: [Color.white.opacity(0.14), Color.white.opacity(0.095)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Clean Apple dark-mode selected row/card fill (neutral graphite lift, zero neon).
    static let selectionGradient = LinearGradient(
        colors: [Color.white.opacity(0.13), Color.white.opacity(0.085)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Specular micro-bevel hairline catching faint top light.
    static let specularBorder = LinearGradient(
        colors: [Color.white.opacity(0.16), Color.white.opacity(0.06)],
        startPoint: .top,
        endPoint: .bottom
    )

    // MARK: - Sculpted Hardware Dimensions

    enum Notch {
        static let earOpen: CGFloat = 14
        static let radiusPeek: CGFloat = 20
        static let radiusOpen: CGFloat = 26
        /// Compact, precision MacBook Pro hardware footprint (not a bloated modal).
        static let openWidth: CGFloat = 840
        static let openHeight: CGFloat = 496
        /// Floating Vorssaint-style satellite orb geometry.
        static let orbSize: CGFloat = 38
        static let orbGap: CGFloat = 11
    }

    // MARK: - Apple-Grade Spring Physics

    enum Motion {
        static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        /// Open from the notch: taut, fluid Dynamic Island spring.
        static var open: Animation { reduce ? .easeInOut(duration: 0.16) : .spring(response: 0.34, dampingFraction: 0.80) }
        /// Close back into the notch: crisp and decisive.
        static var close: Animation { reduce ? .easeInOut(duration: 0.16) : .timingCurve(0.4, 0, 0.2, 1, duration: 0.24) }
        static let contentIn = Animation.easeOut(duration: 0.20)
        static let contentOut = Animation.easeOut(duration: 0.09)
        /// Ease-out quint for rows and cards.
        static let quint = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)
        /// Crisp tactile pop for badges, orbs, and confirmations.
        static let pop = Animation.spring(response: 0.26, dampingFraction: 0.68)
        /// Immediate, critically-damped selection & hover response.
        static var select: Animation { reduce ? .easeOut(duration: 0.08) : .spring(response: 0.16, dampingFraction: 0.94) }
        /// Subtle breathing swell while the hold gesture is pending.
        static var prime: Animation { reduce ? .easeOut(duration: 0.14) : .spring(response: 0.20, dampingFraction: 0.68) }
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

/// Rows and cards rise in cleanly when the panel opens.
struct StaggerIn: ViewModifier {
    let index: Int
    let on: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 7)
            .animation(Theme.Motion.quint.delay(Double(min(index, 7)) * 0.02), value: on)
    }
}

/// Sculpted matte-black Apple hardware keycap (⌥, ⌘, ↩ …).
/// Flips cleanly to crisp white with black ink when `lit`.
struct Keycap: View {
    let label: String
    var size: CGFloat = 20
    var lit = false
    /// Set true when placed inside a pure-white primary button so contrast stays crisp.
    var inverted = false

    var body: some View {
        let filledWhite = lit && !inverted
        let fg: Color = inverted
            ? Color.black.opacity(0.75)
            : (filledWhite ? Color.black : Theme.label2)
        let bg: Color = inverted
            ? Color.black.opacity(0.11)
            : (filledWhite ? Color.white : Color.white.opacity(0.09))
        let stroke: Color = inverted
            ? Color.black.opacity(0.12)
            : (filledWhite ? Color.white : Color.white.opacity(0.14))

        Text(label)
            .font(.system(size: size * 0.52, weight: .semibold, design: .rounded))
            .foregroundStyle(fg)
            .padding(.horizontal, size * 0.26)
            .frame(minWidth: size, minHeight: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(bg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 0.6)
            )
            .offset(y: lit ? 0.75 : 0)
            .scaleEffect(lit ? 0.94 : 1)
            .animation(.spring(response: 0.16, dampingFraction: 0.68), value: lit)
    }
}

/// Tactile circular hardware button used inside cards, headers, and overlays.
struct IconActionButton: View {
    let symbol: String
    var help: String = ""
    var tint: Color = Theme.label2
    var hoverFill: Color = Color.white.opacity(0.15)
    var hoverTint: Color = .white
    var active: Bool = false
    var size: CGFloat = 24
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(active ? Color.black : (hovering ? hoverTint : tint))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(active ? Color.white : (hovering ? hoverFill : Color.white.opacity(0.07)))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            active ? Color.white : Color.white.opacity(hovering ? 0.22 : 0.09),
                            lineWidth: 0.6
                        )
                )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hovering = h } }
        .help(help)
    }
}

/// Vorssaint-inspired floating matte-black hardware satellite orb orbiting outside the notch.
struct HardwareOrbButton: View {
    let symbol: String
    var help: String = ""
    var active: Bool = false
    var badgeCount: Int = 0
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button {
            Feel.soft()
            action()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(active ? Color.black : (hovering ? Color.white : Color.white.opacity(0.82)))
                    .frame(width: Theme.Notch.orbSize, height: Theme.Notch.orbSize)
                    .background(
                        Circle()
                            .fill(active ? Color.white : (hovering ? Theme.surface2 : Color.black))
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                active ? Color.white : Color.white.opacity(hovering ? 0.26 : 0.13),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(color: .black.opacity(0.55), radius: 12, y: 6)

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(active ? Color.white : Color.black)
                        .padding(.horizontal, 4.5)
                        .frame(minWidth: 15, height: 15)
                        .background(Capsule().fill(active ? Color.black : Color.white))
                        .overlay(Capsule().strokeBorder(active ? Color.white : Color.black, lineWidth: 1))
                        .offset(x: 3, y: -3)
                }
            }
            .scaleEffect(hovering ? 1.06 : 1)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(Theme.Motion.select) { hovering = h } }
        .help(help)
    }
}

/// Text with matching search tokens picked out in crisp pure white on subtle neutral ink.
enum Highlight {
    static func text(_ s: String, query: String) -> Text {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.count >= 1 }
        guard !tokens.isEmpty else { return Text(s) }
        var a = AttributedString(s)
        for t in tokens {
            guard let r = a.range(of: t, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            a[r].foregroundColor = .white
            a[r].backgroundColor = Color.white.opacity(0.18)
        }
        return Text(a)
    }
}

/// Clean neutral silver shimmer while thumbnails or captures load.
struct Shimmer: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { g in
            LinearGradient(
                colors: [.clear, Color.white.opacity(0.05), Color.white.opacity(0.10), Color.white.opacity(0.05), .clear],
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
