import SwiftUI

/// Draws the notch surface and whichever content the current state shows.
/// Content is laid out at its final size and revealed by the animated shape,
/// so text never reflows while the surface springs open.
struct NotchRootView: View {
    @ObservedObject var c: NotchController
    @EnvironmentObject var fit: FitController
    @State private var rimFlash = false

    var body: some View {
        ZStack(alignment: .top) {
            if c.mode == .open {
                // Clicks on the transparent margin around the surface close it.
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { c.dismiss() }
            }
            surface
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .onChange(of: c.toast?.id) { _, id in
            guard id != nil, !Theme.Motion.reduce else { return }
            rimFlash = true
            withAnimation(.easeOut(duration: 0.7)) { rimFlash = false }
        }
    }

    private var ambientTint: Color {
        switch c.shown {
        case .peek(.toast):
            if let sw = c.toast?.swatch { return Color(nsColor: sw) }
            if c.toast?.style == .warning { return Theme.warning }
            return c.toast?.opensPanelOnTap == true ? Theme.accent : Theme.success
        case .peek(.shelfDrop):
            return c.dropMessage != nil ? Theme.success : Theme.accent
        case .peek(.tray):
            return c.app.collect.remaining == 0 && !c.app.collect.tray.isEmpty ? Theme.success : Theme.accent
        case .peek(.fit):
            switch fit.state {
            case .done: return Theme.success
            case .tooLarge: return Theme.warning
            case .failed: return Theme.danger
            default: return Theme.accent
            }
        case .open, .collapsed:
            return Theme.accent
        }
    }

    private var surface: some View {
        let shape = NotchShape(bottomRadius: c.bottomRadius, ear: c.ear)
        let target = c.targetSize(c.shown)
        let fullWidth = c.bodyWidth + 2 * c.ear
        let open = Double(min(1, max(0, c.openness)))
        let isPanel = c.shown == .open
        let glow = ambientTint

        return ZStack(alignment: .top) {
            // Multi-layered hardware depth: deep ambient shadow + state-reactive aura.
            shape
                .fill(Color.black)
                .shadow(color: .black.opacity(0.78 * open), radius: isPanel ? 52 : 34, y: isPanel ? 32 : 18)
                .shadow(color: glow.opacity((isPanel ? 0.20 : 0.16) * open), radius: isPanel ? 40 : 24, y: isPanel ? 16 : 8)

            // Deep OLED black-to-obsidian gradient fades in smoothly as it opens.
            shape
                .fill(Theme.panelFill)
                .opacity(open)
                .allowsHitTesting(false)

            // Ambient light pooling softly out from under the physical notch.
            RadialGradient(
                colors: [
                    glow.opacity(isPanel ? 0.22 : (rimFlash ? 0.34 : 0.18)),
                    glow.opacity(0.05),
                    .clear
                ],
                center: .top,
                startRadius: 2,
                endRadius: isPanel ? 480 : 240
            )
            .opacity(open)
            .clipShape(shape)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.35), value: c.shown)

            // Subtle secondary bottom rim sheen on the full panel for optical glass depth.
            if isPanel {
                LinearGradient(
                    colors: [.clear, .clear, Theme.accentTop.opacity(0.045)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(open)
                .clipShape(shape)
                .allowsHitTesting(false)
            }

            content
                .frame(width: target.width, height: target.height, alignment: .top)
                .opacity(c.contentVisible ? 1 : 0)
                .offset(y: c.contentVisible ? 0 : -16)
                .blur(radius: c.contentVisible ? 0 : 7)
                .frame(width: fullWidth, height: c.bodyHeight, alignment: .top)
                .clipShape(shape)

            // Outer contrast ring keeps the black shell razor-sharp over bright wallpapers.
            shape
                .stroke(Color.black.opacity(0.65), lineWidth: 1.5)
                .opacity(open)
                .allowsHitTesting(false)

            // Inner specular hairline: invisible at the top bezel, luminous along the lower curve.
            shape
                .stroke(
                    LinearGradient(
                        colors: [
                            .clear,
                            Color.white.opacity(rimFlash ? 0.22 : 0.08),
                            rimFlash ? glow.opacity(0.65) : Color.white.opacity(0.18)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .opacity(open)
                .allowsHitTesting(false)
        }
        .frame(width: fullWidth, height: c.bodyHeight)
        .contentShape(shape)
        .onTapGesture {} // eat taps on the surface so they don't fall through to the close layer
        .opacity(c.geometry.hasNotch ? 1 : Double(min(1, c.openness * 3)))
    }

    @ViewBuilder private var content: some View {
        switch c.shown {
        case .open: PanelView(c: c)
        case .peek(.tray): TrayStripView(notchHeight: c.geometry.notchSize.height)
        case .peek(.toast):
            ToastView(
                toast: c.toast,
                notchHeight: c.geometry.notchSize.height,
                isHovered: c.isToastHovered,
                onAction: { c.run($0) },
                onHover: { c.toastHovering($0) },
                onTap: { c.toastTapped() }
            )
        case .peek(.shelfDrop):
            ShelfDropView(
                message: c.dropMessage,
                notchHeight: c.geometry.notchSize.height,
                fitEnabled: c.app.settings.fitEnabled,
                hoverFit: c.dragHoverFit,
                fitPreset: c.app.fit.activeDropPreset
            )
        case .peek(.fit):
            FitCardView(notchHeight: c.geometry.notchSize.height, c: c)
        case .collapsed: Color.clear
        }
    }
}
