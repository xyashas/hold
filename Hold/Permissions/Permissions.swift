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
