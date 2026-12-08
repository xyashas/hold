import SwiftUI

/// Draws Hold's pure-black hardware notch housing plus Vorssaint-inspired floating
/// hardware satellite orbs flanking the open notch.
/// Content is laid out at its final size and clipped by the animated shape so text never reflows.
struct NotchRootView: View {
    @ObservedObject var c: NotchController
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var fit: FitController
    @EnvironmentObject var ask: AskController
    @State private var rimFlash = false

    var body: some View {
        ZStack(alignment: .top) {
            if c.mode == .open {
                // Clicks on the transparent margin around the notch + orbs close Hold.
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { c.dismiss() }
            }

            HStack(alignment: .top, spacing: Theme.Notch.orbGap) {
                if hasSatelliteRoom {
                    leftSatelliteDock
                }
                surface
                if hasSatelliteRoom {
                    rightSatelliteDock
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .onChange(of: c.toast?.id) { _, id in
            guard id != nil, !Theme.Motion.reduce else { return }
            rimFlash = true
            withAnimation(.easeOut(duration: 0.55)) { rimFlash = false }
        }
    }

    private var hasSatelliteRoom: Bool {
        c.mode == .open || c.shown == .open
    }

    private var showOrbs: Bool {
        c.shown == .open && c.contentVisible
    }

    // MARK: - Floating Hardware Satellite Docks (Vorssaint / Dynamic Island aesthetic)

    private var leftSatelliteDock: some View {
        VStack(spacing: 9) {
            HardwareOrbButton(
                symbol: "text.viewfinder",
                help: "Grab text or QR from screen (⌘G)"
            ) {
                c.app.grab.start()
            }
            .offset(x: showOrbs ? 0 : 18)
            .scaleEffect(showOrbs ? 1 : 0.72)
            .opacity(showOrbs ? 1 : 0)
            .animation(Theme.Motion.pop.delay(0.02), value: showOrbs)

            HardwareOrbButton(
                symbol: "square.stack.3d.down.right",
                help: collect.isActive
                    ? "Stop Auto-Collect (\(collect.tray.count) queued · ⌘K)"
                    : "Collect copies to paste in order (⌘K)",
                active: collect.isActive,
                badgeCount: collect.isActive ? collect.tray.count : 0
            ) {
                collect.toggle()
            }
            .offset(x: showOrbs ? 0 : 18)
            .scaleEffect(showOrbs ? 1 : 0.72)
            .opacity(showOrbs ? 1 : 0)
            .animation(Theme.Motion.pop.delay(0.055), value: showOrbs)
        }
        .frame(width: Theme.Notch.orbSize)
        .padding(.top, c.geometry.notchSize.height + 16)
        .allowsHitTesting(showOrbs)
    }

    private var rightSatelliteDock: some View {
        VStack(spacing: 9) {
            HardwareOrbButton(
                symbol: "arrow.up.to.line.compact",
                help: "Save & Clear Desktop into notch (⌘⇧S)"
            ) {
                c.saveSession(clear: true)
            }
            .offset(x: showOrbs ? 0 : -18)
            .scaleEffect(showOrbs ? 1 : 0.72)
            .opacity(showOrbs ? 1 : 0)
            .animation(Theme.Motion.pop.delay(0.02), value: showOrbs)

            HardwareOrbButton(
                symbol: "gearshape",
                help: "Settings (⌘,)"
            ) {
                c.openSettings()
            }
            .offset(x: showOrbs ? 0 : -18)
            .scaleEffect(showOrbs ? 1 : 0.72)
            .opacity(showOrbs ? 1 : 0)
            .animation(Theme.Motion.pop.delay(0.055), value: showOrbs)
        }
        .frame(width: Theme.Notch.orbSize)
        .padding(.top, c.geometry.notchSize.height + 16)
        .allowsHitTesting(showOrbs)
    }

    // MARK: - Pure Hardware Notch Surface

    private var surface: some View {
        let shape = NotchShape(bottomRadius: c.bottomRadius, ear: c.ear)
        let target = c.targetSize(c.shown)
        let fullWidth = c.bodyWidth + 2 * c.ear
        let open = Double(min(1, max(0, c.openness)))
        let isPanel = c.shown == .open

        return ZStack(alignment: .top) {
            // Pure pitch OLED hardware shell — fuses seamlessly into the physical MacBook Pro bezel.
            // Deep neutral ambient shadow only; zero purple / neon SaaS glow.
            shape
                .fill(Color.black)
                .shadow(color: .black.opacity(0.66 * open), radius: isPanel ? 42 : 26, y: isPanel ? 24 : 14)
                .shadow(color: .black.opacity(0.32 * open), radius: isPanel ? 12 : 8, y: isPanel ? 4 : 3)

            content
                .frame(width: target.width, height: target.height, alignment: .top)
                .opacity(c.contentVisible ? 1 : 0)
                .offset(y: c.contentVisible ? 0 : -12)
                .blur(radius: c.contentVisible ? 0 : 4)
                .frame(width: fullWidth, height: c.bodyHeight, alignment: .top)
                .clipShape(shape)

            // Crisp outer black anti-aliasing edge keeps the shell sharp over light wallpapers.
            shape
                .stroke(Color.black.opacity(0.75), lineWidth: 1)
                .opacity(open)
                .allowsHitTesting(false)

            // Whisper-thin neutral machined rim along the lower curve (invisible at top bezel).
            shape
                .stroke(
                    LinearGradient(
                        colors: [
                            .clear,
                            Color.white.opacity(rimFlash ? 0.18 : 0.06),
                            Color.white.opacity(rimFlash ? 0.34 : 0.13)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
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
                hoverFit: c.dragHoverFit
            )
        case .collapsed: Color.clear
        }
    }
}
