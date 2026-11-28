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

        return ZStack(alignment: .top) {
            shape
                .fill(Color.black)
                .shadow(color: .black.opacity(0.65 * Double(min(1, c.openness))), radius: 40, y: 26)
                .shadow(color: Theme.accent.opacity(0.10 * Double(min(1, c.openness))), radius: 24, y: 10)

            content
                .frame(width: target.width, height: target.height, alignment: .top)
                .opacity(c.contentVisible ? 1 : 0)
                .offset(y: c.contentVisible ? 0 : -18)
                .blur(radius: c.contentVisible ? 0 : 8)
                .frame(width: fullWidth, height: c.bodyHeight, alignment: .top)
                .clipShape(shape)

            shape
                .stroke(LinearGradient(colors: [.clear, Color.white.opacity(0.06), Color.white.opacity(0.12)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(Double(min(1, c.openness)))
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
        case .peek(.toast): ToastView(toast: c.toast, notchHeight: c.geometry.notchSize.height)
        case .peek(.shelfDrop): ShelfDropView(message: c.dropMessage, notchHeight: c.geometry.notchSize.height)
        case .collapsed: Color.clear
        }
    }
}
