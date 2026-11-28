You are a senior macOS engineer working on **Hold**, a native Mac app that lives in the MacBook notch. Hold ⌥⌘ and a black panel grows out of the notch. From there you can jump to any window, keep everything you copy and paste it back in order, and hold files on a shelf. The feel is Apple-grade: calm, fast and physical.

Two engineers build Hold in parallel. Claude owns the core (notch surface, gesture, panel UI, paste-in-order, file shelf, app wiring). **You own one self-contained module**, described below. Claude already wrote a working stub of your files with the exact public API the rest of the app calls. Your job is to replace that stub with a production implementation **without changing any public signature**.

## Hard rules
- Swift, compiled by Xcode 16 in **Swift 5 language mode**, macOS deployment target **14.0**, **no third-party packages**, **App Sandbox off**.
- Keep every public type, property, method name, parameter label and return type exactly as the stub shows. You may add `private` helpers and new private files. If you truly need a new public API, add it **in addition to** the existing ones and say so at the end.
- Don't edit the contract files (`Models.swift`, `AppSettings.swift`, `Theme.swift`, `Async.swift`) or any file outside your task. They're shown below so you know the types.
- Concurrency: classes the UI touches are `@MainActor`. Inside callbacks from Timer, NSEvent monitors, NotificationCenter or C function pointers, hop with `MainActor.assumeIsolated { ... }` (those callbacks already run on the main thread), or use `Task { @MainActor in ... }` for async work. Never block the main thread with disk I/O, image encoding or capture work; do it in a detached `Task` and publish the results on the main actor.
- No force-unwraps on system APIs. Handle denied permissions, empty states and missing files gracefully. Never crash.
- Log with `os.Logger(subsystem: "app.hold.Hold", category: "<your module>")`.
- Code must compile on the first try. Double-check API names against the macOS 14 SDK. Don't invent APIs.

## Output format (important: I paste your reply straight into the repo)
For **each file**, output exactly:

### `Hold/path/to/File.swift`
```swift
// full file contents, no "..." and no omissions
```

After the files, add:
1. **Notes for Claude:** anything the integrator must know (new public API, Info.plist keys, threading assumptions). Keep it to 5 bullets or fewer.
2. **How to test by hand:** a 5–8 step checklist.

If you have access to the GitHub repo instead, commit on a branch named `gemini/window-switcher` and open a pull request into `main` with the same notes in the description.

## Contract files (read-only for you)

### `Hold/Core/Models.swift`
```swift
// CONTRACT FILE — owned by Claude. Every contributor codes against these types.
// Do not change existing signatures; propose additions in a PR description instead.
import AppKit

/// What a clipboard entry holds.
enum ClipKind: String, Codable, Hashable {
    case text, link, image, file
}

/// One thing Hold has kept from the clipboard.
struct ClipItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var kind: ClipKind
    /// Plain text for `.text`, the URL string for `.link`.
    var text: String?
    /// PNG file name inside `AppPaths.images` for `.image`.
    var imageFileName: String?
    /// Bookmark data for every file in a `.file` item.
    var fileBookmarks: [Data] = []
    var fileNames: [String] = []
    var sourceBundleID: String?
    var sourceAppName: String?
    var createdAt = Date()
    var pinned = false
    /// Stable content hash (SHA-256 hex) used for de-duplication across launches.
    var contentHash = ""

    /// One-line preview used in rows, chips and search.
    var title: String {
        switch kind {
        case .text, .link:
            let t = (text ?? "").prefix(400)
            return t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        case .image:
            return "Image"
        case .file:
            guard let first = fileNames.first else { return "File" }
            return fileNames.count > 1 ? "\(first) + \(fileNames.count - 1) more" : first
        }
    }
}

/// One on-screen window that the switcher can show and raise.
struct WindowInfo: Identifiable, Hashable {
    let id: CGWindowID
    let pid: pid_t
    let bundleID: String?
    let appName: String
    let title: String
    let frame: CGRect

    static func == (a: WindowInfo, b: WindowInfo) -> Bool { a.id == b.id && a.title == b.title }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(title) }
}

/// A file held on the notch shelf (stored as a bookmark, never copied).
struct ShelfFile: Identifiable, Codable, Hashable {
    var id = UUID()
    var bookmark: Data
    var name: String
    var byteSize: Int64
    var addedAt = Date()
}

extension NSPasteboard.PasteboardType {
    /// Marker Hold adds to everything it writes, so the monitor never re-captures it.
    static let holdInternal = NSPasteboard.PasteboardType("app.hold.internal")
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static let autoGenerated = NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")
}

enum AppPaths {
    /// ~/Library/Application Support/Hold (created on first use).
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Hold", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    /// Where clipboard images are stored as PNG.
    static let images: URL = {
        let dir = support.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}

/// App icon lookup with a small cache.
@MainActor enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(bundleID: String?) -> NSImage? {
        guard let id = bundleID else { return nil }
        if let hit = cache[id] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[id] = img
        return img
    }
}

/// Lets the onboarding screen react the moment the user performs the hold gesture.
@MainActor final class GestureEvents: ObservableObject {
    @Published var holdCount = 0
}
```

### `Hold/Core/AppSettings.swift`
```swift
// CONTRACT FILE — owned by Claude.
import AppKit
import ServiceManagement

/// Which modifier pair opens Hold when held.
enum TriggerKeys: String, CaseIterable, Identifiable, Codable {
    case optionCommand, controlOption, controlCommand

    var id: String { rawValue }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .optionCommand: return [.option, .command]
        case .controlOption: return [.control, .option]
        case .controlCommand: return [.control, .command]
        }
    }

    /// Key symbols in display order, e.g. ["⌥", "⌘"].
    var symbols: [String] {
        switch self {
        case .optionCommand: return ["⌥", "⌘"]
        case .controlOption: return ["⌃", "⌥"]
        case .controlCommand: return ["⌃", "⌘"]
        }
    }

    var label: String { symbols.joined() }
}

/// All user preferences. Every property persists to UserDefaults on change.
@MainActor final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    static let defaultExcludedApps = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.apple.keychainaccess", "com.apple.Passwords", "com.lastpass.LastPass",
        "com.dashlane.dashlanephonefinal", "org.keepassxc.keepassxc",
    ]

    /// Allowed values for `historyLimit`; 0 means unlimited.
    static let historyLimitOptions = [100, 500, 2000, 0]

    private let d = UserDefaults.standard

    @Published var trigger: TriggerKeys { didSet { d.set(trigger.rawValue, forKey: "trigger") } }
    @Published var hoverToPeek: Bool { didSet { d.set(hoverToPeek, forKey: "hoverToPeek") } }
    @Published var copyToasts: Bool { didSet { d.set(copyToasts, forKey: "copyToasts") } }
    /// Max clipboard items kept (pinned items never count). 0 = unlimited.
    @Published var historyLimit: Int { didSet { d.set(historyLimit, forKey: "historyLimit") } }
    @Published var excludedBundleIDs: [String] { didSet { d.set(excludedBundleIDs, forKey: "excludedBundleIDs") } }
    @Published var onboardingDone: Bool { didSet { d.set(onboardingDone, forKey: "onboardingDone") } }
    @Published var launchAtLogin: Bool {
        didSet {
            do {
                if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Hold: launch at login change failed: \(error.localizedDescription)")
            }
        }
    }

    private init() {
        trigger = TriggerKeys(rawValue: d.string(forKey: "trigger") ?? "") ?? .optionCommand
        hoverToPeek = d.object(forKey: "hoverToPeek") as? Bool ?? false
        copyToasts = d.object(forKey: "copyToasts") as? Bool ?? true
        historyLimit = d.object(forKey: "historyLimit") as? Int ?? 500
        excludedBundleIDs = d.stringArray(forKey: "excludedBundleIDs") ?? AppSettings.defaultExcludedApps
        onboardingDone = d.bool(forKey: "onboardingDone")
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
```

---

# Your task: Gemini task 2, the window switcher engine

You own **`Hold/Features/Windows/WindowService.swift`**. It powers the "Find it" part of Hold: the grid of live window thumbnails in the notch panel, and jumping to the exact window you pick.

## How Claude's code uses yours
- `AppState` creates `let windows = WindowService()` and injects it into SwiftUI as an `@EnvironmentObject`.
- Each time the panel opens, Claude calls `Task { await windows.refresh() }`. The panel shows `windows.windows`, MRU order first; the "All" tab shows the first 4.
- For each card, Claude shows `windows.thumbnails[window.id]` (an `NSImage` drawn into a 176 × 110 pt card, aspect-fill), or `windows.appIcon(for:)` while there's no thumbnail.
- When the user picks a card, Claude closes the panel, then calls `windows.activate(window)`.

## Requirements
1. **List** with ScreenCaptureKit: `try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)`.
   - Keep windows that have `windowLayer == 0`, a non-empty title (or app name as fallback), are at least 120 × 80 pt, and have an owning application.
   - Exclude Hold itself (`Bundle.main.bundleIdentifier`) and system UI: Dock, Window Server, Control Center, Notification Center, Spotlight, SystemUIServer, loginwindow, screencaptureui. Keep off-screen windows only when they're minimized windows of normal apps (they belong in the switcher); drop other off-screen windows, which are usually hidden helpers.
   - Use `windowID`, `owningApplication.processID`, `bundleIdentifier`, `applicationName`, `title` and `frame` to build `WindowInfo`.
   - If ScreenCaptureKit throws (no Screen Recording permission), fall back to `CGWindowListCopyWindowInfo` like the stub does, so the app still lists windows (titles may be missing; use the app name).
2. **MRU order:**
   - Observe `NSWorkspace.didActivateApplicationNotification` from `init`, and keep an app-activation order.
   - Inside each app, keep the order ScreenCaptureKit / CGWindowList returns (front to back).
   - Remember window ids you've activated through `activate`, so they jump to the front.
   - The currently frontmost window goes first.
3. **Thumbnails:** `SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow:), configuration:)` (macOS 14).
   - Configuration: width/height = card size × 2 (352 × 220) **scaled to preserve the window's aspect ratio**, `showsCursor = false`, `scalesToFit = true`, `ignoreShadowsSingleWindow = true`.
   - Capture up to the first 30 windows concurrently with a `TaskGroup`, at most 6 in flight.
   - Publish each thumbnail as it arrives (don't wait for all of them).
   - Cache by window id for 2 s; a `refresh()` within 2 s reuses the cache.
   - Drop cache entries for windows that no longer exist.
   - No permission → no thumbnails, no prompts, no errors surfaced.
4. **Activate the exact window:**
   1. If the window is minimized, un-minimize it via AX (`kAXMinimizedAttribute = false`).
   2. `NSRunningApplication(processIdentifier:)?.activate(options: [])`.
   3. Then, via Accessibility: `AXUIElementCreateApplication(pid)` → `kAXWindowsAttribute`. Match the `WindowInfo` by title first, then by frame (AX position/size, top-left origin, compare within 2 pt). Then `AXUIElementPerformAction(window, kAXRaiseAction as CFString)` and set `kAXMainAttribute` to true.
   4. If AX isn't trusted, just activate the app.
   - Also record the id for MRU.
5. `appIcon(for:)` returns the running app's icon (cache it by pid), or the `macwindow` SF Symbol.
6. `refresh()` must publish the window list in under 30 ms after ScreenCaptureKit returns. Thumbnails stream in after. It must be safe to call `refresh()` again while a previous one is in flight: cancel or coalesce it, and never publish stale results over newer ones.
7. Everything published goes out on the main actor. Do capture and conversion work off the main actor. `CGImage` → `NSImage(cgImage:size:)` is fine.

## The stub you're replacing (shows the exact API)

### `Hold/Features/Windows/WindowService.swift`
```swift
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
```

Output the file in full (plus any private helper files you add under `Hold/Features/Windows/`).
