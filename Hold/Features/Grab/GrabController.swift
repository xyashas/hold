import AppKit
import CryptoKit
import ScreenCaptureKit

/// Grab: drag a box over any part of the screen and the text inside it is copied.
/// Works on images, videos, locked PDFs, screen shares, anything you can see.
/// A QR code in the box is read too. Everything runs on-device.
///
/// Open it by holding ⌥⌘ and tapping G, with ⌘G in the panel, or from the menu bar.
@MainActor final class GrabController {
    private(set) var isActive = false

    unowned let app: AppState
    private var overlays: [GrabOverlayWindow] = []
    private var monitors: [Any] = []
    private var previousApp: NSRunningApplication?
    private var work: Task<Void, Never>?

    init(app: AppState) {
        self.app = app
    }

    func start() {
        guard !isActive else { return }
        guard Permissions.hasScreenRecording else {
            // Say what's needed and take the user straight there. macOS only applies the
            // permission after Hold restarts, so say that too.
            if app.notch.mode == .open { app.notch.dismiss(restoreFocus: false) }
            Permissions.requestScreenRecording()
            after(0.3) { [weak self] in
                self?.app.notch.showNotice(title: "Grab needs Screen Recording",
                                           detail: "Turn on Hold in Settings, then reopen Hold",
                                           symbol: "rectangle.dashed.badge.record", style: .warning)
            }
            after(0.9) { Permissions.openScreenRecordingSettings() }
            return
        }
        isActive = true
        let wasOpen = app.notch.mode == .open
        if wasOpen { app.notch.dismiss(restoreFocus: true) }
        // Let the panel fold away (and focus return to your app) before the overlay appears.
        after(wasOpen ? 0.22 : 0) { [weak self] in self?.present() }
    }

    func cancel() {
        guard isActive else { return }
        close(after: 0)
    }

    // MARK: overlay

    private func present() {
        guard isActive else { return }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() {
            previousApp = front
        }
        for screen in NSScreen.screens {
            let w = GrabOverlayWindow(screen: screen)
            w.selection.onSelect = { [weak self, weak w] rect in
                guard let self, let w else { return }
                self.selected(rect, in: w)
            }
            w.selection.onCancel = { [weak self] in self?.cancel() }
            w.orderFrontRegardless()
            overlays.append(w)
        }
        // Take focus for the moment of the grab so esc and the crosshair always work;
        // `close` hands it straight back to the app you were in.
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let target = overlays.first { NSMouseInRect(mouse, $0.frame, false) } ?? overlays.first
        target?.makeKey()
        if let target { _ = target.makeFirstResponder(target.selection) }
        NSCursor.crosshair.set()

        // Esc should cancel even if another app grabbed key focus in the meantime.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard e.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.cancel() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard e.keyCode == 53 else { return e }
            MainActor.assumeIsolated { self?.cancel() }
            return nil
        }) { monitors.append(m) }
    }

    private func selected(_ rect: CGRect, in window: GrabOverlayWindow) {
        // Other screens step back; this one keeps the box while it reads.
        for o in overlays where o !== window {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                o.animator().alphaValue = 0
            }
        }
        window.selection.beginScan()

        let height = window.frame.height
        let source = CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
        let displayID = window.displayID
        let scale = window.backingScaleFactor
        let started = Date()

        work = Task { @MainActor [weak self] in
            let image = await Self.capture(source, displayID: displayID, scale: scale)
            var found: TextRecognizer.Result?
            if let image { found = await TextRecognizer.read(image) }
            // Keep the scan on screen long enough to read as "working", not as a flicker.
            let wait = 0.55 - Date().timeIntervalSince(started)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard let self, !Task.isCancelled, self.isActive else { return }
            self.deliver(found, captured: image != nil, window: window)
        }
    }

    private func deliver(_ found: TextRecognizer.Result?, captured: Bool, window: GrabOverlayWindow) {
        let text = (found?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let code = found?.code?.trimmingCharacters(in: .whitespacesAndNewlines)

        // A QR code wins when it's a link, or when there's no readable text around it.
        let value: String
        if let code, !code.isEmpty, text.isEmpty || Self.isWebURL(code) {
            value = code
        } else {
            value = text
        }

        guard !value.isEmpty else {
            window.selection.finish(success: false)
            close(after: 0.45)
            after(0.5) { [weak self] in
                self?.app.notch.showNotice(title: captured ? "No text found" : "Couldn't read the screen",
                                           detail: captured ? "Try a bigger box around the text" : "Check Screen Recording in Settings",
                                           symbol: "text.magnifyingglass", style: .warning)
            }
            return
        }

        window.selection.finish(success: true)
        Feel.engage()

        let kind: ClipKind = Self.isWebURL(value) ? .link : .text
        let item = ClipItem(kind: kind, text: value, sourceBundleID: nil, sourceAppName: "Grab",
                            contentHash: Self.sha256(value))
        app.clipboard.add(item)
        app.monitor.ignore(changeCount: app.clipboard.write(item))
        let lines = value == text ? max(1, found?.lineCount ?? 1) : 1

        close(after: 0.42)
        after(0.48) { [weak self] in self?.app.didGrab(item, lines: lines) }
    }

    private func close(after delay: Double) {
        work?.cancel()
        work = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        let closing = overlays
        overlays.removeAll()
        isActive = false
        after(delay) { [weak self] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.16
                for o in closing { o.animator().alphaValue = 0 }
            }, completionHandler: {
                MainActor.assumeIsolated {
                    for o in closing { o.orderOut(nil) }
                    NSCursor.arrow.set()
                }
            })
            // Hand typing back to the app you were in.
            self?.previousApp?.activate(options: [])
            self?.previousApp = nil
        }
    }

    // MARK: capture

    /// Captures `rect` (display points, top-left origin) of one display at full resolution.
    /// Hold's own windows (this overlay, the notch) are left out of the picture.
    private nonisolated static func capture(_ rect: CGRect, displayID: CGDirectDisplayID, scale: CGFloat) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return nil }
            let mine = content.applications.filter { $0.processID == getpid() }
            let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            config.width = max(1, Int((rect.width * scale).rounded()))
            config.height = max(1, Int((rect.height * scale).rounded()))
            config.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            NSLog("Hold: grab capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static func isWebURL(_ s: String) -> Bool {
        guard !s.contains(where: \.isWhitespace), let u = URL(string: s), let scheme = u.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && u.host != nil
    }

    private static func sha256(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
