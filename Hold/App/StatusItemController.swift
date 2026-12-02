import AppKit

/// The menu-bar item: a template "Notch H" glyph with a small menu.
@MainActor final class StatusItemController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private unowned let app: AppState
    private weak var delegate: AppDelegate?

    init(app: AppState, delegate: AppDelegate) {
        self.app = app
        self.delegate = delegate
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        if let button = item.button {
            let img = NSImage(named: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Hold")
            img?.isTemplate = true
            button.image = img
            button.setAccessibilityLabel("Hold")
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let trigger = app.settings.trigger.label
        add(menu, "Open Hold   (hold \(trigger))", #selector(openHold))
        if app.settings.askEnabled {
            add(menu, "Ask Your Screen   (\(trigger)A)", #selector(askScreen))
        }
        add(menu, "Grab Text from Screen   (\(trigger)G)", #selector(grabText))
        add(menu, app.collect.isActive ? "Stop Collecting" : "Start Collecting", #selector(toggleCollect))
        if app.settings.fitEnabled {
            add(menu, "Fit a File to App Limit…", #selector(fitFile))
        }
        add(menu, "Save Window Session", #selector(saveSession))
        add(menu, "Save Session & Clear Desktop", #selector(saveAndClear))
        menu.addItem(.separator())
        let hideItem = NSMenuItem(title: "Hide from Screen Share", action: #selector(toggleHideFromCapture), keyEquivalent: "")
        hideItem.target = self
        hideItem.state = app.settings.hideFromScreenCapture ? .on : .off
        menu.addItem(hideItem)
        add(menu, "Clear Clipboard History…", #selector(clearHistory))
        add(menu, "Settings…", #selector(openSettings), key: ",")
        add(menu, "Welcome & Permissions…", #selector(openWelcome))
        menu.addItem(.separator())
        add(menu, "Quit Hold", #selector(quit), key: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        menu.addItem(mi)
    }

    @objc private func openHold() {
        // Let the menu finish closing first so the panel can take focus.
        after(0.15) { [weak self] in self?.app.notch.open() }
    }

    @objc private func askScreen() {
        after(0.2) { [weak self] in self?.app.ask.startFromScreen() }
    }

    @objc private func toggleCollect() { app.collect.toggle() }

    @objc private func saveSession() { app.notch.saveSession(clear: false) }
    @objc private func saveAndClear() { app.notch.saveSession(clear: true) }
    @objc private func toggleHideFromCapture() {
        app.settings.hideFromScreenCapture.toggle()
        let hidden = app.settings.hideFromScreenCapture
        app.notch.showNotice(
            title: hidden ? "Hidden from screen share" : "Visible for recording",
            detail: hidden ? "Hold won\u{2019}t appear on Zoom, Meet, or recordings" : "Hold will now show up in QuickTime & screen recordings",
            symbol: hidden ? "eye.slash.fill" : "record.circle",
            style: .success
        )
    }

    @objc private func fitFile() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Choose a file to Fit"
        panel.prompt = "Fit"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            app.fit.start(with: url)
        }
    }

    @objc private func grabText() {
        // Wait for the menu to close so the overlay can take the mouse.
        after(0.2) { [weak self] in self?.app.grab.start() }
    }

    @objc private func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "Pinned items are kept. This can't be undone."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            app.clipboard.clear(keepPinned: true)
        }
    }

    @objc private func openSettings() { delegate?.showSettings() }
    @objc private func openWelcome() { delegate?.showOnboarding() }
    @objc private func quit() { NSApp.terminate(nil) }
}
