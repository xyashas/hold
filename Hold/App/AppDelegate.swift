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
        app.settings.$trigger.sink { [weak self] t in
            self?.grabKey?.register(keyCode: kVK_ANSI_G, modifiers: t.flags)
        }.store(in: &bag)

        status = StatusItemController(app: app, delegate: self)

        if !app.settings.onboardingDone {
            showOnboarding()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        app.notch.open()
        return false
    }

    // MARK: windows

    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Hold Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(settings: app.settings, clipboard: app.clipboard))
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 620),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.backgroundColor = .black
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            let view = OnboardingView(events: app.gestureEvents, settings: app.settings) { [weak self] in
                self?.onboardingWindow?.close()
            }
            w.contentView = NSHostingView(rootView: view)
            w.center()
            onboardingWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }
}
