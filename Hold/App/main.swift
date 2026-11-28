import AppKit

// Hold is an agent app (LSUIElement): no Dock icon, just the notch and a menu-bar item.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
