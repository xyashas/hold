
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
{{WINDOWS}}
```

Output the file in full (plus any private helper files you add under `Hold/Features/Windows/`).
