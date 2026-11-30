import AppKit
import ApplicationServices
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Captures active screen context for Ask:
/// 1. Frontmost non-Hold window screenshot (via ScreenCaptureKit, downscaled to crisp 1440px JPEG).
/// 2. Currently selected text (via Accessibility, zero clipboard disruption).
/// 3. Respects the user's excluded privacy app list (never captures password managers).
enum AskCapture {
    private static let maxImageEdge: CGFloat = 1440
    private static let jpegQuality: CGFloat = 0.78

    /// Captures the frontmost app's active window + selected text + latest clipboard text.
    @MainActor
    static func captureActiveContext(
        preferredApp: NSRunningApplication?,
        excludedBundleIDs: [String],
        clipboardText: String?
    ) async -> AskContext {
        let targetApp: NSRunningApplication? = {
            if let preferredApp, preferredApp.processIdentifier != getpid(), !preferredApp.isTerminated {
                return preferredApp
            }
            if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() {
                return front
            }
            return nil
        }()

        let bundleID = targetApp?.bundleIdentifier
        let appName = targetApp?.localizedName
        let excluded = bundleID.map { excludedBundleIDs.contains($0) } ?? false

        if excluded {
            return AskContext(
                appName: appName,
                bundleID: bundleID,
                windowTitle: nil,
                selectedText: nil,
                clipboardText: clipboardText,
                imageJPEGData: nil,
                imageSize: nil,
                isExcludedApp: true,
                sourceLabel: "Protected app"
            )
        }

        let selectedText = readSelectedText(for: targetApp)
        var capturedTitle: String?
        var jpegData: Data?
        var imgSize: CGSize?
        var sourceLabel = "Active window"

        if Permissions.hasScreenRecording {
            let pid = targetApp?.processIdentifier
            let shot = await captureWindowOrDisplay(preferredPID: pid, excludedBundleIDs: excludedBundleIDs)
            capturedTitle = shot.title
            jpegData = shot.jpeg
            imgSize = shot.size
            if let label = shot.sourceLabel { sourceLabel = label }
        }

        return AskContext(
            appName: appName,
            bundleID: bundleID,
            windowTitle: capturedTitle,
            selectedText: selectedText,
            clipboardText: clipboardText,
            imageJPEGData: jpegData,
            imageSize: imgSize,
            isExcludedApp: false,
            sourceLabel: sourceLabel
        )
    }

    /// Captures a specific window (e.g. from right-click → "Ask Hold about this…").
    @MainActor
    static func captureSpecificWindow(
        _ window: WindowInfo,
        excludedBundleIDs: [String],
        clipboardText: String?
    ) async -> AskContext {
        let excluded = window.bundleID.map { excludedBundleIDs.contains($0) } ?? false
        if excluded {
            return AskContext(
                appName: window.appName,
                bundleID: window.bundleID,
                windowTitle: window.title,
                clipboardText: clipboardText,
                isExcludedApp: true,
                sourceLabel: "Protected app"
            )
        }

        var jpeg: Data?
        var size: CGSize?
        if Permissions.hasScreenRecording,
           let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
           let scWin = content.windows.first(where: { $0.windowID == window.id }),
           let cg = await captureSCWindow(scWin) {
            let encoded = await encodeJPEGOffMain(cg)
            jpeg = encoded?.0
            size = encoded?.1
        }

        return AskContext(
            appName: window.appName,
            bundleID: window.bundleID,
            windowTitle: window.title,
            clipboardText: clipboardText,
            imageJPEGData: jpeg,
            imageSize: size,
            isExcludedApp: false,
            sourceLabel: window.appName
        )
    }

    /// Builds an Ask context from a local image URL (clipboard image or shelf file).
    static func captureImageFile(
        url: URL,
        title: String,
        appName: String? = nil,
        bundleID: String? = nil,
        clipboardText: String? = nil
    ) async -> AskContext {
        let encoded: (Data, CGSize)? = await Task.detached(priority: .userInitiated) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                return nil
            }
            return encodeJPEG(cg)
        }.value

        return AskContext(
            appName: appName,
            bundleID: bundleID,
            windowTitle: title,
            clipboardText: clipboardText,
            imageJPEGData: encoded?.0,
            imageSize: encoded?.1,
            isExcludedApp: false,
            sourceLabel: "Attached image"
        )
    }

    // MARK: - Private helpers

    private struct CaptureResult: Sendable {
        var title: String?
        var jpeg: Data?
        var size: CGSize?
        var sourceLabel: String?
    }

    private static func captureWindowOrDisplay(
        preferredPID: pid_t?,
        excludedBundleIDs: [String]
    ) async -> CaptureResult {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else {
            return CaptureResult()
        }

        let selfPID = getpid()
        let excludedSet = Set(excludedBundleIDs)

        // Prefer the largest normal on-screen window owned by the frontmost app.
        let candidates = content.windows.filter { w in
            guard w.isOnScreen,
                  w.windowLayer == 0,
                  w.frame.width >= 120,
                  w.frame.height >= 90,
                  let owner = w.owningApplication,
                  owner.processID != selfPID,
                  !excludedSet.contains(owner.bundleIdentifier)
            else { return false }
            return true
        }

        let targetWindow: SCWindow? = {
            if let preferredPID,
               let match = candidates
                .filter({ $0.owningApplication?.processID == preferredPID })
                .max(by: { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }) {
                return match
            }
            return candidates.first
        }()

        if let scWin = targetWindow, let cg = await captureSCWindow(scWin) {
            let encoded = await encodeJPEGOffMain(cg)
            return CaptureResult(
                title: scWin.title,
                jpeg: encoded?.0,
                size: encoded?.1,
                sourceLabel: scWin.owningApplication?.applicationName ?? "Active window"
            )
        }

        // Fallback: capture the main display excluding Hold and any excluded privacy apps.
        if let display = content.displays.first {
            let excludedApps = content.applications.filter { app in
                app.processID == selfPID || excludedSet.contains(app.bundleIdentifier)
            }
            let filter = SCContentFilter(display: display, excludingApplications: excludedApps, exceptingWindows: [])
            let cfg = SCStreamConfiguration()
            let scale = min(1.5, maxImageEdge / max(CGFloat(display.width), CGFloat(display.height)))
            cfg.width = max(1, Int((CGFloat(display.width) * scale).rounded()))
            cfg.height = max(1, Int((CGFloat(display.height) * scale).rounded()))
            cfg.showsCursor = false
            if let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) {
                let encoded = await encodeJPEGOffMain(cg)
                return CaptureResult(
                    title: "Screen",
                    jpeg: encoded?.0,
                    size: encoded?.1,
                    sourceLabel: "Full display"
                )
            }
        }

        return CaptureResult()
    }

    private static func captureSCWindow(_ window: SCWindow) async -> CGImage? {
        let f = window.frame
        guard f.width > 40, f.height > 40 else { return nil }
        let scale = min(2.0, maxImageEdge / max(f.width, f.height))
        let cfg = SCStreamConfiguration()
        cfg.width = max(1, Int((f.width * scale).rounded()))
        cfg.height = max(1, Int((f.height * scale).rounded()))
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window),
            configuration: cfg
        )
    }

    /// Reads the currently highlighted text via Accessibility without modifying the clipboard.
    @MainActor
    private static func readSelectedText(for app: NSRunningApplication?) -> String? {
        guard Permissions.hasAccessibility else { return nil }

        func readFromElement(_ element: AXUIElement) -> String? {
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value)
            guard err == .success, let str = value as? String else { return nil }
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        if let pid = app?.processIdentifier {
            let axApp = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(axApp, 0.35)
            var focused: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
               let f = focused {
                let el = f as! AXUIElement
                AXUIElementSetMessagingTimeout(el, 0.35)
                if let text = readFromElement(el) { return text }
            }
        }

        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.35)
        var focused: CFTypeRef?
        if AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
           let f = focused {
            let el = f as! AXUIElement
            AXUIElementSetMessagingTimeout(el, 0.35)
            return readFromElement(el)
        }
        return nil
    }

    private static func encodeJPEGOffMain(_ cgImage: CGImage) async -> (Data, CGSize)? {
        await Task.detached(priority: .userInitiated) {
            encodeJPEG(cgImage)
        }.value
    }

    private static func encodeJPEG(_ cgImage: CGImage) -> (Data, CGSize)? {
        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        guard srcW > 0, srcH > 0 else { return nil }

        let targetImage: CGImage
        let outW: Int
        let outH: Int

        if max(srcW, srcH) > maxImageEdge {
            let ratio = maxImageEdge / max(srcW, srcH)
            outW = max(1, Int((srcW * ratio).rounded()))
            outH = max(1, Int((srcH * ratio).rounded()))
            let cs = CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) {
                ctx.interpolationQuality = .high
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: outW, height: outH))
                targetImage = ctx.makeImage() ?? cgImage
            } else {
                targetImage = cgImage
            }
        } else {
            outW = cgImage.width
            outH = cgImage.height
            targetImage = cgImage
        }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: jpegQuality]
        CGImageDestinationAddImage(dest, targetImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (data as Data, CGSize(width: outW, height: outH))
    }
}
