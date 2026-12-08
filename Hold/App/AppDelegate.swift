import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var app: AppState!
    private var status: StatusItemController!
    private var gesture: HoldGesture!
    /// ⌥⌘G (or the chosen trigger keys + G) from anywhere: Grab.
    private var grabKey: GlobalHotKey?
    /// ⌥⌘A (or the chosen trigger keys + A) from anywhere: Ask Your Screen.
    private var askKey: GlobalHotKey?
    private var axTimer: Timer?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let app = AppState()
        self.app = app
        app.openSettings = { [weak self] in self?.showSettings() }
        app.start()

        gesture = HoldGesture()
        gesture.trigger = app.settings.trigger.flags
        app.settings.$trigger.sink { [weak self] t in self?.gesture.trigger = t.flags }.store(in: &bag)
        gesture.onHold = { [weak self] in
            guard let self else { return }
            self.app.gestureEvents.holdCount += 1
            // While onboarding is up, the gesture is only being practised.
            if self.onboardingWindow?.isVisible == true { return }
            self.app.notch.holdBegan()
        }
        gesture.onRelease = { [weak self] in self?.app.notch.holdEnded() }
        gesture.onPrime = { [weak self] on in
            guard let self, self.onboardingWindow?.isVisible != true else { return }
            self.app.notch.prime(on)
        }
        gesture.start()

        grabKey = GlobalHotKey(id: 1, keyCode: kVK_ANSI_G, modifiers: app.settings.trigger.flags) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.onboardingWindow?.isVisible != true else { return }
                self.gesture.interrupt()
                self.app.grab.start()
            }
        }
        askKey = GlobalHotKey(id: 2, keyCode: kVK_ANSI_A, modifiers: app.settings.trigger.flags) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.onboardingWindow?.isVisible != true, self.app.settings.askEnabled else { return }
                self.gesture.interrupt()
                self.app.ask.startFromScreen()
            }
        }
        app.settings.$trigger.sink { [weak self] t in
            self?.grabKey?.register(keyCode: kVK_ANSI_G, modifiers: t.flags)
            self?.askKey?.register(keyCode: kVK_ANSI_A, modifiers: t.flags)
        }.store(in: &bag)

        status = StatusItemController(app: app, delegate: self)

        if !app.settings.onboardingDone {
            showOnboarding()
        }

        if Permissions.isTranslocated {
            after(0.6) { [weak self] in self?.offerMoveToApplications() }
        }
        watchAccessibility()
    }

    // MARK: permissions

    /// Launched from Downloads: macOS runs a temporary copy and permissions won't stick.
    private func offerMoveToApplications() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Move Hold to Applications?"
        alert.informativeText = "Hold is running from your Downloads folder, so macOS won't remember the permissions you give it. Moving it to Applications fixes that. Hold will reopen by itself."
        alert.addButton(withTitle: "Move and Reopen")
        alert.addButton(withTitle: "Not Now")
        if alert.runModal() == .alertFirstButtonReturn { Permissions.moveToApplicationsAndRelaunch() }
    }

    /// When Accessibility is switched on while Hold is running, start using it right away:
    /// key monitors created before the permission existed are re-created, no restart needed.
    private func watchAccessibility() {
        guard !Permissions.hasAccessibility else { return }
        axTimer?.invalidate()
        axTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, Permissions.hasAccessibility else { return }
                t.invalidate()
                self.axTimer = nil
                self.gesture.stop()
                self.gesture.start()
                self.app.collect.installPasteWatcher()
                self.app.notch.showNotice(title: "Accessibility is on", detail: "Hold \(self.app.settings.trigger.label) anywhere to open Hold",
                                          symbol: "checkmark.shield.fill", style: .success)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        app.notch.open()
        return false
    }

    // MARK: windows

    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 540),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Hold Settings"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.backgroundColor = NSColor(hex: 0x0C0C0E)
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(settings: app.settings, clipboard: app.clipboard) { [weak self] in
                self?.settingsWindow?.close()
                self?.showOnboarding()
            })
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Welcome to Hold"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.backgroundColor = NSColor(hex: 0x0C0C0E)
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            let view = OnboardingView(events: app.gestureEvents, settings: app.settings) { [weak self] in
                self?.onboardingWindow?.close()
                after(0.28) { [weak self] in
                    self?.app.notch.open()
                }
            }
            w.contentView = NSHostingView(rootView: view)
            w.center()
            onboardingWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }
}
