// OWNER: Gemini task 2 (this is Claude's working stub — replace the body, keep every public signature).
// Stub: lists windows with CGWindowList, no thumbnails, raises the app (not the exact window).
import AppKit

@MainActor final class WindowService: ObservableObject {
    /// Most recently used first. Never includes Hold's own windows.
    @Published private(set) var windows: [WindowInfo] = []
    /// Live thumbnails keyed by window id. Missing entries show the app icon instead.
    @Published private(set) var thumbnails: [CGWindowID: NSImage] = [:]

    init() {}

    /// Reloads the window list, then thumbnails. Never throws; safe without Screen Recording permission.
    func refresh() async {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        let me = getpid()
        windows = list.compactMap { d -> WindowInfo? in
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let num = d[kCGWindowNumber as String] as? CGWindowID else { return nil }
            let owner = d[kCGWindowOwnerName as String] as? String ?? ""
            let title = d[kCGWindowName as String] as? String ?? ""
            var frame = CGRect.zero
            if let b = d[kCGWindowBounds as String] as? NSDictionary {
                frame = CGRect(dictionaryRepresentation: b as CFDictionary) ?? .zero
            }
            guard frame.width > 120, frame.height > 80 else { return nil }
            let app = NSRunningApplication(processIdentifier: pid)
            return WindowInfo(id: num, pid: pid, bundleID: app?.bundleIdentifier,
                              appName: app?.localizedName ?? owner,
                              title: title.isEmpty ? (app?.localizedName ?? owner) : title, frame: frame)
        }
    }

    /// Brings that exact window to the front.
    func activate(_ window: WindowInfo) {
        NSRunningApplication(processIdentifier: window.pid)?.activate(options: [])
    }

    func appIcon(for window: WindowInfo) -> NSImage {
        NSRunningApplication(processIdentifier: window.pid)?.icon
            ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
            ?? NSImage()
    }
}
