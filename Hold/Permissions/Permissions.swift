// OWNER: Gemini task 3. Integrated by Claude unchanged.
import AppKit
import ApplicationServices
import os

@MainActor enum Permissions {
    private static let logger = Logger(subsystem: "app.hold.Hold", category: "Permissions")

    /// Needed for paste-back, paste-in-order, the hold gesture and raising exact windows.
    static var hasAccessibility: Bool {
        AXIsProcessTrusted()
    }

    /// Shows the system Accessibility prompt (once per app identity).
    static func promptAccessibility() {
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(opts)
        logger.info("Prompted Accessibility permission (currently trusted: \(trusted, privacy: .public))")
    }

    /// Needed for live window thumbnails and window titles.
    static var hasScreenRecording: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecording() {
        let granted = CGRequestScreenCaptureAccess()
        logger.info("Requested Screen Recording permission (granted: \(granted, privacy: .public))")
    }

    /// Prompts Accessibility and opens System Settings right to the Accessibility pane.
    static func requestAndOpenAccessibility() {
        promptAccessibility()
        if !hasAccessibility {
            openAccessibilitySettings()
        }
    }

    /// Requests Screen Recording (registering Hold in Privacy & Security) and opens the pane
    /// directly so repeated clicks never appear unresponsive on macOS 14/15+.
    static func requestAndOpenScreenRecording() {
        let granted = CGRequestScreenCaptureAccess()
        logger.info("Requested Screen Recording permission (granted: \(granted, privacy: .public))")
        if !granted {
            after(0.15) {
                openScreenRecordingSettings()
            }
        }
    }

    static func openAccessibilitySettings() {
        openSettings(
            primary: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            fallback: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
        )
    }

    static func openScreenRecordingSettings() {
        openSettings(
            primary: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            fallback: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
        )
    }

    private static func openSettings(primary: String, fallback: String) {
        if let url = URL(string: primary), NSWorkspace.shared.open(url) {
            return
        }
        if let fallbackURL = URL(string: fallback), NSWorkspace.shared.open(fallbackURL) {
            return
        }
        if let rootURL = URL(string: "x-apple.systempreferences:com.apple.preference.security"),
           NSWorkspace.shared.open(rootURL) {
            logger.warning("Fell back to Privacy & Security root pane for settings URL")
            return
        }
        logger.error("Failed to open System Settings for \(primary, privacy: .public)")
    }
}

// MARK: - Recovery for test builds (added by Claude)

extension Permissions {
    /// macOS runs a quarantined app launched from Downloads out of a random read-only copy
    /// ("App Translocation"). Permissions given to that copy don't stick.
    static var isTranslocated: Bool { Bundle.main.bundlePath.contains("/AppTranslocation/") }

    /// Clears every saved Accessibility / Screen Recording decision for Hold (stale entries
    /// from older builds look "on" in System Settings but don't apply), then asks again.
    /// Hold may only reset its own entries; this needs no admin password.
    static func resetAndAskAgain() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        for service in ["Accessibility", "ScreenCapture"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", service, id]
            do {
                try p.run()
                p.waitUntilExit()
            } catch {
                logger.error("tccutil reset \(service, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        promptAccessibility()
        openAccessibilitySettings()
    }

    /// Copies Hold into /Applications, clears the download quarantine flag so macOS stops
    /// translocating it, opens the new copy and quits this one. Falls back to showing Finder.
    static func moveToApplicationsAndRelaunch() {
        let fm = FileManager.default
        let src = Bundle.main.bundleURL
        let dest = URL(fileURLWithPath: "/Applications").appendingPathComponent(src.lastPathComponent)
        do {
            if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }
            try fm.copyItem(at: src, to: dest)
            let x = Process()
            x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            x.arguments = ["-dr", "com.apple.quarantine", dest.path]
            try? x.run()
            x.waitUntilExit()
            let log = logger
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: dest, configuration: cfg) { _, error in
                DispatchQueue.main.async {
                    if let error { log.error("Relaunch failed: \(error.localizedDescription, privacy: .public)") }
                    NSApp.terminate(nil)
                }
            }
        } catch {
            logger.error("Move to Applications failed: \(error.localizedDescription, privacy: .public)")
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
            NSWorkspace.shared.activateFileViewerSelecting([src])
        }
    }
}
