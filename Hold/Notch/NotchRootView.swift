import SwiftUI

/// Draws the notch surface and whichever content the current state shows.
/// Content is laid out at its final size and revealed by the animated shape,
/// so text never reflows while the surface springs open.
struct NotchRootView: View {
    @ObservedObject var c: NotchController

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
    }

    private var surface: some View {
        let shape = NotchShape(bottomRadius: c.bottomRadius, ear: c.ear)
        let target = c.targetSize(c.shown)
        let fullWidth = c.bodyWidth + 2 * c.ear
        let open = Double(min(1, max(0, c.openness)))
        let isPanel = c.shown == .open

        return ZStack(alignment: .top) {
            // depth: a long soft drop shadow plus a faint violet bloom
            shape
                .fill(Color.black)
                .shadow(color: .black.opacity(0.7 * open), radius: 46, y: 30)
                .shadow(color: Theme.accent.opacity((isPanel ? 0.16 : 0.10) * open), radius: 34, y: 14)
            // the gradient only fades in as it opens, so the collapsed notch stays pure black
            shape
                .fill(Theme.panelFill)
                .opacity(open)
                .allowsHitTesting(false)

            // a violet glow pooling under the notch, like light leaking out of it
            RadialGradient(colors: [Theme.accent.opacity(isPanel ? 0.20 : 0.14), Theme.accent.opacity(0.04), .clear],
                           center: .top, startRadius: 2, endRadius: isPanel ? 460 : 240)
                .opacity(open)
                .clipShape(shape)
                .allowsHitTesting(false)

            content
                .frame(width: target.width, height: target.height, alignment: .top)
                .opacity(c.contentVisible ? 1 : 0)
                .offset(y: c.contentVisible ? 0 : -18)
                .blur(radius: c.contentVisible ? 0 : 8)
                .frame(width: fullWidth, height: c.bodyHeight, alignment: .top)
                .clipShape(shape)

            // hairline edge: invisible where it meets the bezel, brightest at the bottom
            shape
                .stroke(LinearGradient(colors: [.clear, Color.white.opacity(0.07), Color.white.opacity(0.16)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 1)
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
            ToastView(toast: c.toast, notchHeight: c.geometry.notchSize.height,
                      onAction: { c.run($0) }, onHover: { c.toastHovering($0) })
        case .peek(.shelfDrop): ShelfDropView(message: c.dropMessage, notchHeight: c.geometry.notchSize.height)
        case .collapsed: Color.clear
        }
    }
}
