// OWNER: Gemini task 2. Integrated by Claude (CFBoolean casts changed to CFTypeRef).
import AppKit
import ApplicationServices
import OSLog
import ScreenCaptureKit

@MainActor final class WindowService: ObservableObject {
    /// Most recently used first. Never includes Hold's own windows.
    @Published private(set) var windows: [WindowInfo] = []
    /// Live thumbnails keyed by window id. Missing entries show the app icon instead.
    @Published private(set) var thumbnails: [CGWindowID: NSImage] = [:]

    nonisolated private static let logger = Logger(subsystem: "app.hold.Hold", category: "WindowService")

    nonisolated private static let minWindowWidth: CGFloat = 120
    nonisolated private static let minWindowHeight: CGFloat = 80
    nonisolated private static let cardPixelWidth: CGFloat = 352   // 176 pt × 2
    nonisolated private static let cardPixelHeight: CGFloat = 220  // 110 pt × 2
    private static let maxThumbnailCount = 30
    nonisolated private static let maxConcurrentCaptures = 6
    private static let thumbnailCacheTTL: TimeInterval = 2.0
    nonisolated private static let frameMatchTolerance: CGFloat = 12.0
    private static let maxTrackedWindowIDs = 200
    nonisolated private static let axMessagingTimeout: Float = 0.5
    nonisolated private static let sessionAXMessagingTimeout: Float = 0.25
    nonisolated private static let sessionPerWindowTimeout: TimeInterval = 0.35

    /// AX subroles that represent genuinely non-standard UI chrome (popovers, sheets, floating tools)
    /// rather than real user windows. Using a blocklist preserves Electron/custom-chrome apps whose
    /// main windows report `AXUnknown` or an empty subrole.
    nonisolated private static let nonStandardAXSubroles: Set<String> = [
        kAXSystemDialogSubrole as String,
        kAXFloatingWindowSubrole as String,
        kAXSystemFloatingWindowSubrole as String,
        "AXPopover",
        "AXSheet",
        "AXDrawer",
        "AXHelpTag",
        "AXMenu",
        "AXNotificationCenterBanner",
        "AXNotificationCenterAlert",
    ]

    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }

    nonisolated private static let excludedBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowServer",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
        "com.apple.systemuiserver",
        "com.apple.loginwindow",
        "com.apple.screencaptureui",
    ]

    nonisolated private static let excludedAppNames: Set<String> = [
        "Dock",
        "Window Server",
        "WindowServer",
        "Control Center",
        "Notification Center",
        "Spotlight",
        "SystemUIServer",
        "loginwindow",
        "screencaptureui",
    ]

    private struct CachedThumbnail {
        let image: NSImage
        let capturedAt: TimeInterval
    }

    private struct AppMetadata: Sendable {
        let bundleID: String?
        let localizedName: String?
        let isRegular: Bool
        let isHidden: Bool
        let isTerminated: Bool
    }

    private struct WindowSnapshot {
        let windows: [WindowInfo]
        let scWindowsByID: [CGWindowID: SCWindow]
        let canCaptureThumbnails: Bool
    }

    /// Most recently activated application PIDs (index 0 is most recent).
    private var appActivationOrder: [pid_t] = []
    /// Most recently activated window IDs via `activate(_:)` (index 0 is most recent).
    private var windowActivationOrder: [CGWindowID] = []
    /// Thumbnail cache keyed by window ID with monotonic uptime timestamps.
    private var thumbnailCache: [CGWindowID: CachedThumbnail] = [:]
    /// Cached application icons keyed by PID.
    private var iconCache: [pid_t: NSImage] = [:]
    private lazy var fallbackWindowIcon: NSImage = {
        NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil) ?? NSImage()
    }()

    /// Monotonic counter used to discard stale refresh/capture results.
    private var refreshGeneration: UInt64 = 0
    private var listTask: Task<WindowSnapshot, Never>?
    private var thumbnailTask: Task<Void, Never>?

    nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []

    init() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier != myPID {
            appActivationOrder.append(frontmost.processIdentifier)
        }

        let center = NSWorkspace.shared.notificationCenter

        let activateObserver = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self,
                      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                let pid = app.processIdentifier
                guard pid != ProcessInfo.processInfo.processIdentifier else { return }
                self.recordAppActivation(pid)
            }
        }

        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self,
                      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                let pid = app.processIdentifier
                self.iconCache.removeValue(forKey: pid)
                self.appActivationOrder.removeAll { $0 == pid }
            }
        }

        workspaceObservers = [activateObserver, terminateObserver]
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
    }

    /// Reloads the window list, then thumbnails. Never throws; safe without Screen Recording permission.
    func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration

        listTask?.cancel()
        thumbnailTask?.cancel()

        let myPID = ProcessInfo.processInfo.processIdentifier
        let myBundleID = Bundle.main.bundleIdentifier
        let runningApps = snapshotRunningApps()

        let task = Task.detached(priority: .userInitiated) {
            await Self.fetchWindowSnapshot(
                myPID: myPID,
                myBundleID: myBundleID,
                runningApps: runningApps
            )
        }
        listTask = task

        let snapshot = await task.value

        guard generation == refreshGeneration, !Task.isCancelled else { return }

        let ordered = sortMRU(snapshot.windows)
        windows = ordered

        let validIDs = Set(ordered.map(\.id))
        let validPIDs = Set(ordered.map(\.pid))
        thumbnailCache = thumbnailCache.filter { validIDs.contains($0.key) }
        thumbnails = thumbnails.filter { validIDs.contains($0.key) }
        iconCache = iconCache.filter { validPIDs.contains($0.key) }

        guard snapshot.canCaptureThumbnails else {
            if !thumbnails.isEmpty { thumbnails.removeAll() }
            if !thumbnailCache.isEmpty { thumbnailCache.removeAll() }
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        var pendingCaptures: [(CGWindowID, SCWindow)] = []
        pendingCaptures.reserveCapacity(min(ordered.count, Self.maxThumbnailCount))

        for info in ordered.prefix(Self.maxThumbnailCount) {
            if let cached = thumbnailCache[info.id],
               now - cached.capturedAt < Self.thumbnailCacheTTL {
                if thumbnails[info.id] == nil {
                    thumbnails[info.id] = cached.image
                }
                continue
            }
            if let scWindow = snapshot.scWindowsByID[info.id] {
                pendingCaptures.append((info.id, scWindow))
            }
        }

        guard !pendingCaptures.isEmpty else { return }

        let targets = pendingCaptures
        thumbnailTask = Task.detached(priority: .userInitiated) { [weak self] in
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                var nextIndex = 0
                let initialBatch = min(Self.maxConcurrentCaptures, targets.count)

                while nextIndex < initialBatch {
                    let (id, scWindow) = targets[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        let cgImage = await Self.captureThumbnail(for: scWindow)
                        return (id, cgImage)
                    }
                }

                for await (id, cgImage) in group {
                    if Task.isCancelled {
                        group.cancelAll()
                        break
                    }

                    if let cgImage {
                        await self?.publishThumbnail(cgImage, for: id, generation: generation)
                    }

                    if nextIndex < targets.count, !Task.isCancelled {
                        let (nextID, nextWindow) = targets[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            let nextImage = await Self.captureThumbnail(for: nextWindow)
                            return (nextID, nextImage)
                        }
                    }
                }
            }
        }
    }

    /// Brings that exact window to the front.
    func activate(_ window: WindowInfo) {
        recordAppActivation(window.pid)
        recordWindowActivation(window.id)

        guard AXIsProcessTrusted() else {
            NSRunningApplication(processIdentifier: window.pid)?.activate(options: [])
            return
        }

        Task.detached(priority: .userInitiated) {
            Self.activateWindowWithAX(window)
        }
    }

    // MARK: - Closing (added by Claude)

    /// Closes that exact window by pressing its close button through Accessibility, the same
    /// as clicking the red dot, so the app still asks about unsaved changes. The card is
    /// removed straight away; a refresh shortly after reconciles with what really happened.
    func close(_ window: WindowInfo) {
        guard AXIsProcessTrusted() else { return }
        windows.removeAll { $0.id == window.id }
        thumbnails[window.id] = nil
        Task.detached(priority: .userInitiated) {
            Self.closeWithAX(window)
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            await self?.refresh()
        }
    }

    /// Quits the app that owns the window (the app asks about unsaved work as usual).
    func quitApp(of window: WindowInfo) {
        windows.removeAll { $0.pid == window.pid }
        NSRunningApplication(processIdentifier: window.pid)?.terminate()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            await self?.refresh()
        }
    }

    private nonisolated static func closeWithAX(_ target: WindowInfo) {
        let appElement = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)
        guard let axWindow = findMatchingAXWindow(in: appElement, for: target) else { return }
        var button: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWindow, kAXCloseButtonAttribute as CFString, &button) == .success,
           let b = button, CFGetTypeID(b) == AXUIElementGetTypeID() {
            let err = AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
            if err != .success { logger.debug("Close press failed for \(target.id): AXError \(err.rawValue)") }
        }
    }

    func appIcon(for window: WindowInfo) -> NSImage {
        if let cached = iconCache[window.pid] {
            return cached
        }
        if let icon = NSRunningApplication(processIdentifier: window.pid)?.icon
            ?? AppIcons.icon(bundleID: window.bundleID) {
            iconCache[window.pid] = icon
            return icon
        }
        return fallbackWindowIcon
    }

    // MARK: - MRU Tracking & Ordering

    private func recordAppActivation(_ pid: pid_t) {
        appActivationOrder.removeAll { $0 == pid }
        appActivationOrder.insert(pid, at: 0)
    }

    private func recordWindowActivation(_ id: CGWindowID) {
        windowActivationOrder.removeAll { $0 == id }
        windowActivationOrder.insert(id, at: 0)
        if windowActivationOrder.count > Self.maxTrackedWindowIDs {
            windowActivationOrder.removeLast(windowActivationOrder.count - Self.maxTrackedWindowIDs)
        }
    }

    private func sortMRU(_ input: [WindowInfo]) -> [WindowInfo] {
        guard input.count > 1 else { return input }

        let myPID = ProcessInfo.processInfo.processIdentifier
        if let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           frontmostPID != myPID,
           appActivationOrder.first != frontmostPID {
            recordAppActivation(frontmostPID)
        }

        var appRankMap: [pid_t: Int] = [:]
        appRankMap.reserveCapacity(appActivationOrder.count)
        for (index, pid) in appActivationOrder.enumerated() {
            appRankMap[pid] = index
        }

        var windowRankMap: [CGWindowID: Int] = [:]
        windowRankMap.reserveCapacity(windowActivationOrder.count)
        for (index, id) in windowActivationOrder.enumerated() {
            windowRankMap[id] = index
        }

        // Preserve z-order grouping for apps not yet seen in appActivationOrder.
        var firstZIndexByPID: [pid_t: Int] = [:]
        for (index, info) in input.enumerated() where firstZIndexByPID[info.pid] == nil {
            firstZIndexByPID[info.pid] = index
        }

        let knownAppCount = appActivationOrder.count
        let indexed = input.enumerated().map { ($0.offset, $0.element) }

        return indexed.sorted { lhs, rhs in
            let (lZ, lWin) = lhs
            let (rZ, rWin) = rhs

            let lAppRank = appRankMap[lWin.pid] ?? (knownAppCount + (firstZIndexByPID[lWin.pid] ?? lZ))
            let rAppRank = appRankMap[rWin.pid] ?? (knownAppCount + (firstZIndexByPID[rWin.pid] ?? rZ))
            if lAppRank != rAppRank {
                return lAppRank < rAppRank
            }

            let lWinRank = windowRankMap[lWin.id] ?? Int.max
            let rWinRank = windowRankMap[rWin.id] ?? Int.max
            if lWinRank != rWinRank {
                return lWinRank < rWinRank
            }

            return lZ < rZ
        }.map(\.1)
    }

    // MARK: - Publishing

    private func publishThumbnail(_ cgImage: CGImage, for id: CGWindowID, generation: UInt64) {
        guard generation == refreshGeneration else { return }
        guard windows.contains(where: { $0.id == id }) else { return }

        let size = NSSize(
            width: CGFloat(cgImage.width) / 2.0,
            height: CGFloat(cgImage.height) / 2.0
        )
        let image = NSImage(cgImage: cgImage, size: size)
        thumbnailCache[id] = CachedThumbnail(
            image: image,
            capturedAt: ProcessInfo.processInfo.systemUptime
        )
        thumbnails[id] = image
    }

    private func snapshotRunningApps() -> [pid_t: AppMetadata] {
        var map: [pid_t: AppMetadata] = [:]
        let apps = NSWorkspace.shared.runningApplications
        map.reserveCapacity(apps.count)
        for app in apps {
            map[app.processIdentifier] = AppMetadata(
                bundleID: app.bundleIdentifier,
                localizedName: app.localizedName,
                isRegular: app.activationPolicy == .regular,
                isHidden: app.isHidden,
                isTerminated: app.isTerminated
            )
        }
        return map
    }

    /// Screen frames converted to CoreGraphics global top-left coordinates.
    private func snapshotScreenCGRects() -> [CGRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        return NSScreen.screens.map { screen in
            let f = screen.frame
            return CGRect(
                x: f.origin.x,
                y: primaryHeight - f.maxY,
                width: f.width,
                height: f.height
            )
        }
    }

    // MARK: - Session Window Filtering & Hiding

    /// Returns only real, visible, movable, standard windows currently on the active Space.
    /// Excludes non-standard windows (popovers, sheets, dialogs, floating panels), invisible
    /// windows, off-canvas windows, already-hidden apps, and off-space/minimized windows.
    /// Preserves front-to-back z-order.
    func fetchMovableOnScreenWindows() async -> [WindowInfo] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let myBundleID = Bundle.main.bundleIdentifier
        let runningApps = snapshotRunningApps()
        let screenRects = snapshotScreenCGRects()
        let axTrusted = AXIsProcessTrusted()

        return await Task.detached(priority: .userInitiated) {
            let candidates = Self.fetchOnScreenCandidates(
                myPID: myPID,
                myBundleID: myBundleID,
                runningApps: runningApps,
                screenRects: screenRects
            )
            guard axTrusted, !candidates.isEmpty else {
                return candidates
            }
            return await Self.filterStandardMovableWindowsWithAX(candidates)
        }.value
    }

    /// Reliably hides every target window (and any remaining visible regular app) without
    /// blocking the main thread.
    ///
    /// Why a plain `hide()` loop leaves 1–2 windows behind on macOS:
    /// - Hiding the frontmost regular app makes macOS activate (and un-hide) the next app.
    /// - macOS often refuses to hide the last remaining regular app (or re-activates Finder)
    ///   when triggered from an `LSUIElement` menu-bar app.
    ///
    /// Fix: hide non-frontmost apps first, then the frontmost app + `hideOtherApplications`,
    /// then verify against **actual on-screen CGWindowList windows** (not just `app.isHidden`).
    /// Any PID that still has visible layer-0 windows gets `kAXHiddenAttribute` and, if still
    /// on screen, concurrent per-window `kAXMinimizedAttribute = true` fallback (which macOS
    /// never refuses even for the last active app).
    func hideWindows(_ targets: [WindowInfo]) async {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let myBundleID = Bundle.main.bundleIdentifier
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier

        var targetWindowsByPID: [pid_t: [WindowInfo]] = [:]
        for w in targets where w.pid != myPID {
            targetWindowsByPID[w.pid, default: []].append(w)
        }

        var candidatePIDs = Set(targetWindowsByPID.keys)
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            if app.activationPolicy == .regular, pid != myPID, !app.isTerminated, !app.isHidden {
                candidatePIDs.insert(pid)
            }
        }

        // 1. Fast atomic path on main actor: claim focus and hide every other app at once
        // (same system call as ⌥⌘H from Hold), then follow up on any regular apps still visible.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.hideOtherApplications(nil)
        for pid in candidatePIDs where pid != frontmostPID {
            if let app = NSRunningApplication(processIdentifier: pid), !app.isHidden, !app.isTerminated {
                _ = app.hide()
            }
        }
        if let frontmostPID, frontmostPID != myPID, candidatePIDs.contains(frontmostPID),
           let frontApp = NSRunningApplication(processIdentifier: frontmostPID),
           !frontApp.isHidden, !frontApp.isTerminated {
            _ = frontApp.hide()
        }

        guard !candidatePIDs.isEmpty else { return }

        let axTrusted = AXIsProcessTrusted()
        let runningApps = snapshotRunningApps()
        let screenRects = snapshotScreenCGRects()
        let windowsMap = targetWindowsByPID
        let initialPIDs = candidatePIDs

        // Give the fast-path system hide a short beat to settle in WindowServer.
        try? await Task.sleep(nanoseconds: 70_000_000)

        await Task.detached(priority: .userInitiated) {
            // 2. Check ACTUAL on-screen windows rather than trusting `app.isHidden` alone.
            let pass1Stragglers = Self.remainingOnScreenPIDs(
                myPID: myPID,
                myBundleID: myBundleID,
                runningApps: runningApps,
                screenRects: screenRects,
                trackedPIDs: initialPIDs
            )

            if !pass1Stragglers.isEmpty {
                await withTaskGroup(of: Void.self) { group in
                    for pid in pass1Stragglers {
                        let appWindows = windowsMap[pid] ?? []
                        group.addTask {
                            await Self.hideOrMinimizeApp(
                                pid: pid,
                                targetWindows: appWindows,
                                axTrusted: axTrusted,
                                forceMinimizeFallback: true
                            )
                        }
                    }
                }
            }

            // 3. Verification sweep: catch any last-app / Finder window macOS re-activated.
            try? await Task.sleep(nanoseconds: 85_000_000)
            let pass2Stragglers = Self.remainingOnScreenPIDs(
                myPID: myPID,
                myBundleID: myBundleID,
                runningApps: runningApps,
                screenRects: screenRects,
                trackedPIDs: initialPIDs
            )

            if !pass2Stragglers.isEmpty, axTrusted {
                await withTaskGroup(of: Void.self) { group in
                    for pid in pass2Stragglers {
                        group.addTask {
                            _ = await Self.runWithTimeout(seconds: Self.sessionPerWindowTimeout, fallback: false) {
                                Self.minimizeAllStandardWindowsWithAX(pid: pid)
                            }
                        }
                    }
                }
            }
        }.value
    }

    /// Immediately un-minimizes any minimized standard windows of the given PIDs concurrently
    /// off the main thread (used by SessionStore.restore so fallback-minimized windows come
    /// back straight away underneath the restore animation).
    nonisolated static func unminimizeWindows(for pids: [pid_t]) async {
        guard AXIsProcessTrusted(), !pids.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for pid in Set(pids) {
                group.addTask {
                    _ = await runWithTimeout(seconds: sessionPerWindowTimeout, fallback: false) {
                        let appElement = AXUIElementCreateApplication(pid)
                        AXUIElementSetMessagingTimeout(appElement, sessionAXMessagingTimeout)
                        var value: CFTypeRef?
                        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
                              let axWindows = value as? [AXUIElement] else {
                            return false
                        }
                        var changed = false
                        for axWindow in axWindows {
                            AXUIElementSetMessagingTimeout(axWindow, sessionAXMessagingTimeout)
                            if isMinimized(axWindow) {
                                if AXUIElementSetAttributeValue(axWindow, kAXMinimizedAttribute as CFString, false as CFTypeRef) == .success {
                                    changed = true
                                }
                            }
                        }
                        return changed
                    }
                }
            }
        }
    }

    private nonisolated static func remainingOnScreenPIDs(
        myPID: pid_t,
        myBundleID: String?,
        runningApps: [pid_t: AppMetadata],
        screenRects: [CGRect],
        trackedPIDs: Set<pid_t>
    ) -> Set<pid_t> {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var visiblePIDs = Set<pid_t>()
        for entry in list {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  pid != myPID else {
                continue
            }
            if let isOnscreen = entry[kCGWindowIsOnscreen as String] as? Bool, !isOnscreen {
                continue
            }
            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  frame.width >= minWindowWidth,
                  frame.height >= minWindowHeight else {
                continue
            }
            if !screenRects.isEmpty {
                let onSomeScreen = screenRects.contains { screen in
                    let inter = screen.intersection(frame)
                    return !inter.isNull && inter.width >= 40 && inter.height >= 40
                }
                guard onSomeScreen else { continue }
            }

            if trackedPIDs.contains(pid) {
                visiblePIDs.insert(pid)
                continue
            }
            if let meta = runningApps[pid], meta.isRegular, !meta.isTerminated {
                let ownerName = entry[kCGWindowOwnerName as String] as? String ?? ""
                let appName = (meta.localizedName?.isEmpty == false ? meta.localizedName : nil) ?? ownerName
                if !isExcluded(pid: pid, bundleID: meta.bundleID, appName: appName, myPID: myPID, myBundleID: myBundleID) {
                    visiblePIDs.insert(pid)
                }
            }
        }
        return visiblePIDs
    }

    private nonisolated static func runWithTimeout<T: Sendable>(
        seconds: TimeInterval,
        fallback: T,
        work: @escaping @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            let flag = OnceFlag()
            let queue = DispatchQueue.global(qos: .userInitiated)
            queue.async {
                let result = work()
                if flag.claim() {
                    continuation.resume(returning: result)
                }
            }
            queue.asyncAfter(deadline: .now() + seconds) {
                if flag.claim() {
                    continuation.resume(returning: fallback)
                }
            }
        }
    }

    private nonisolated static func fetchOnScreenCandidates(
        myPID: pid_t,
        myBundleID: String?,
        runningApps: [pid_t: AppMetadata],
        screenRects: [CGRect]
    ) -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var result: [WindowInfo] = []
        result.reserveCapacity(list.count)

        for entry in list {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let windowID = entry[kCGWindowNumber as String] as? CGWindowID else {
                continue
            }

            if let isOnscreen = entry[kCGWindowIsOnscreen as String] as? Bool, !isOnscreen {
                continue
            }

            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }

            guard let meta = runningApps[pid],
                  meta.isRegular,
                  !meta.isHidden,
                  !meta.isTerminated else {
                continue
            }

            let ownerName = entry[kCGWindowOwnerName as String] as? String ?? ""
            let bundleID = meta.bundleID
            let appName = (meta.localizedName?.isEmpty == false ? meta.localizedName : nil) ?? ownerName

            if isExcluded(pid: pid, bundleID: bundleID, appName: appName, myPID: myPID, myBundleID: myBundleID) {
                continue
            }

            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  frame.width >= minWindowWidth,
                  frame.height >= minWindowHeight,
                  abs(frame.origin.x) < 10_000,
                  abs(frame.origin.y) < 10_000 else {
                continue
            }

            if !screenRects.isEmpty {
                let visibleOnSomeScreen = screenRects.contains { screen in
                    let intersection = screen.intersection(frame)
                    return !intersection.isNull && intersection.width >= 40 && intersection.height >= 40
                }
                guard visibleOnSomeScreen else { continue }
            }

            let rawTitle = (entry[kCGWindowName as String] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let displayTitle = rawTitle.isEmpty ? appName : rawTitle
            guard !displayTitle.isEmpty else { continue }

            result.append(
                WindowInfo(
                    id: windowID,
                    pid: pid,
                    bundleID: bundleID,
                    appName: appName,
                    title: displayTitle,
                    frame: frame
                )
            )
        }

        return result
    }

    /// Concurrently validates candidate windows per PID via Accessibility with per-app timeouts,
    /// filtering out non-standard windows (popovers, sheets, floating panels, dialogs) and
    /// already-minimized windows. Unresponsive apps fall back to keeping their CG candidates.
    private nonisolated static func filterStandardMovableWindowsWithAX(_ candidates: [WindowInfo]) async -> [WindowInfo] {
        let grouped = Dictionary(grouping: candidates, by: \.pid)
        var rejectedIDs = Set<CGWindowID>()

        await withTaskGroup(of: Set<CGWindowID>.self) { group in
            for (pid, appCandidates) in grouped {
                group.addTask {
                    await runWithTimeout(seconds: sessionPerWindowTimeout, fallback: Set<CGWindowID>()) {
                        Self.invalidWindowIDsWithAX(pid: pid, candidates: appCandidates)
                    }
                }
            }
            for await invalid in group {
                rejectedIDs.formUnion(invalid)
            }
        }

        guard !rejectedIDs.isEmpty else { return candidates }
        return candidates.filter { !rejectedIDs.contains($0.id) }
    }

    private nonisolated static func invalidWindowIDsWithAX(pid: pid_t, candidates: [WindowInfo]) -> Set<CGWindowID> {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, sessionAXMessagingTimeout)

        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        guard status == .success, let axWindows = value as? [AXUIElement], !axWindows.isEmpty else {
            return []
        }

        // Snapshot AX metadata for this app's windows once so we don't repeat IPC per candidate.
        struct AXWindowMeta {
            let title: String?
            let frame: CGRect?
            let role: String?
            let subrole: String?
            let minimized: Bool
        }

        var metas: [AXWindowMeta] = []
        metas.reserveCapacity(axWindows.count)
        for ax in axWindows {
            AXUIElementSetMessagingTimeout(ax, sessionAXMessagingTimeout)
            metas.append(
                AXWindowMeta(
                    title: axStringAttribute(ax, kAXTitleAttribute as CFString),
                    frame: axFrame(ax),
                    role: axStringAttribute(ax, kAXRoleAttribute as CFString),
                    subrole: axStringAttribute(ax, kAXSubroleAttribute as CFString),
                    minimized: isMinimized(ax)
                )
            )
        }

        var invalid = Set<CGWindowID>()
        for candidate in candidates {
            let match = metas.first(where: { framesMatch($0.frame, candidate.frame) })
                ?? metas.first(where: { $0.title == candidate.title })
            guard let match else { continue }

            if match.minimized {
                invalid.insert(candidate.id)
                continue
            }
            if let role = match.role, role != (kAXWindowRole as String) {
                invalid.insert(candidate.id)
                continue
            }
            if let subrole = match.subrole, nonStandardAXSubroles.contains(subrole) {
                invalid.insert(candidate.id)
                continue
            }
        }
        return invalid
    }

    private nonisolated static func hideOrMinimizeApp(
        pid: pid_t,
        targetWindows: [WindowInfo],
        axTrusted: Bool,
        forceMinimizeFallback: Bool = true
    ) async {
        guard let app = NSRunningApplication(processIdentifier: pid),
              !app.isTerminated else {
            return
        }

        // 1. Polite hide via NSRunningApplication.
        _ = app.hide()

        guard axTrusted else { return }

        // 2. Accessibility kAXHiddenAttribute with timeout.
        _ = await runWithTimeout(seconds: sessionPerWindowTimeout, fallback: false) {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, sessionAXMessagingTimeout)
            return AXUIElementSetAttributeValue(
                appElement,
                kAXHiddenAttribute as CFString,
                true as CFTypeRef
            ) == .success
        }

        // Give WindowServer a tiny beat to apply the hide before checking if windows remain.
        try? await Task.sleep(nanoseconds: 55_000_000)
        if !hasVisibleLayerZeroWindow(for: pid) {
            return
        }

        guard forceMinimizeFallback else { return }

        // 3. Reliable fallback: minimize every visible standard window of this PID (macOS never
        // refuses kAXMinimizedAttribute even for the last remaining regular app or Finder).
        var minimizedAny = false
        if !targetWindows.isEmpty {
            await withTaskGroup(of: Bool.self) { group in
                for target in targetWindows {
                    group.addTask {
                        await runWithTimeout(seconds: sessionPerWindowTimeout, fallback: false) {
                            Self.minimizeWindowWithAX(target)
                        }
                    }
                }
                for await ok in group where ok {
                    minimizedAny = true
                }
            }
        }

        if !minimizedAny || hasVisibleLayerZeroWindow(for: pid) {
            _ = await runWithTimeout(seconds: sessionPerWindowTimeout, fallback: false) {
                Self.minimizeAllStandardWindowsWithAX(pid: pid)
            }
        }
    }

    private nonisolated static func hasVisibleLayerZeroWindow(for pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }
        for entry in list {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  (entry[kCGWindowOwnerPID as String] as? pid_t) == pid else {
                continue
            }
            if let isOnscreen = entry[kCGWindowIsOnscreen as String] as? Bool, !isOnscreen {
                continue
            }
            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  frame.width >= minWindowWidth,
                  frame.height >= minWindowHeight else {
                continue
            }
            return true
        }
        return false
    }

    private nonisolated static func minimizeWindowWithAX(_ target: WindowInfo) -> Bool {
        let appElement = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(appElement, sessionAXMessagingTimeout)
        guard let axWindow = findMatchingAXWindow(in: appElement, for: target) else {
            return false
        }
        AXUIElementSetMessagingTimeout(axWindow, sessionAXMessagingTimeout)
        return AXUIElementSetAttributeValue(
            axWindow,
            kAXMinimizedAttribute as CFString,
            true as CFTypeRef
        ) == .success
    }

    private nonisolated static func minimizeAllStandardWindowsWithAX(pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, sessionAXMessagingTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let axWindows = value as? [AXUIElement] else {
            return false
        }
        var minimizedAny = false
        for axWindow in axWindows {
            AXUIElementSetMessagingTimeout(axWindow, sessionAXMessagingTimeout)
            if let role = axStringAttribute(axWindow, kAXRoleAttribute as CFString),
               role != (kAXWindowRole as String) {
                continue
            }
            if let subrole = axStringAttribute(axWindow, kAXSubroleAttribute as CFString),
               nonStandardAXSubroles.contains(subrole) {
                continue
            }
            if isMinimized(axWindow) { continue }
            if AXUIElementSetAttributeValue(axWindow, kAXMinimizedAttribute as CFString, true as CFTypeRef) == .success {
                minimizedAny = true
            }
        }
        return minimizedAny
    }

    // MARK: - Window Discovery (Off Main Actor)

    private nonisolated static func fetchWindowSnapshot(
        myPID: pid_t,
        myBundleID: String?,
        runningApps: [pid_t: AppMetadata]
    ) async -> WindowSnapshot {
        // Avoid triggering a Screen Recording prompt if permission has not been granted.
        if CGPreflightScreenCaptureAccess() {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    true,
                    onScreenWindowsOnly: false
                )
                return buildSnapshot(
                    from: content.windows,
                    myPID: myPID,
                    myBundleID: myBundleID,
                    runningApps: runningApps
                )
            } catch {
                logger.debug("ScreenCaptureKit unavailable, falling back to CGWindowList: \(error.localizedDescription, privacy: .public)")
            }
        }

        let fallbackWindows = fetchWindowsWithCGWindowList(
            myPID: myPID,
            myBundleID: myBundleID,
            runningApps: runningApps
        )
        return WindowSnapshot(
            windows: fallbackWindows,
            scWindowsByID: [:],
            canCaptureThumbnails: false
        )
    }

    private nonisolated static func buildSnapshot(
        from scWindows: [SCWindow],
        myPID: pid_t,
        myBundleID: String?,
        runningApps: [pid_t: AppMetadata]
    ) -> WindowSnapshot {
        let visibleAlphaIDs = fetchPositiveAlphaWindowIDs()

        var result: [WindowInfo] = []
        result.reserveCapacity(scWindows.count)
        var scByID: [CGWindowID: SCWindow] = [:]
        scByID.reserveCapacity(scWindows.count)

        for scWindow in scWindows {
            guard scWindow.windowLayer == 0,
                  let owner = scWindow.owningApplication else {
                continue
            }

            let pid = owner.processID
            let bundleID = owner.bundleIdentifier.isEmpty
                ? runningApps[pid]?.bundleID
                : owner.bundleIdentifier
            let appName = owner.applicationName.isEmpty
                ? (runningApps[pid]?.localizedName ?? "")
                : owner.applicationName

            if isExcluded(pid: pid, bundleID: bundleID, appName: appName, myPID: myPID, myBundleID: myBundleID) {
                continue
            }

            let frame = scWindow.frame
            guard frame.width >= minWindowWidth, frame.height >= minWindowHeight else {
                continue
            }

            let trimmedTitle = (scWindow.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            if !scWindow.isOnScreen {
                // Keep off-screen windows only when they are minimized windows of normal apps;
                // drop hidden helpers (non-regular apps, untitled backing windows, zero-alpha, or off-canvas).
                let isRegularApp = runningApps[pid]?.isRegular ?? false
                let hasPositiveAlpha = visibleAlphaIDs.contains(scWindow.windowID)
                let hasSaneOrigin = abs(frame.origin.x) < 10_000 && abs(frame.origin.y) < 10_000
                guard isRegularApp, !trimmedTitle.isEmpty, hasPositiveAlpha, hasSaneOrigin else {
                    continue
                }
            }

            let displayTitle = trimmedTitle.isEmpty ? appName : trimmedTitle
            guard !displayTitle.isEmpty else { continue }

            let info = WindowInfo(
                id: scWindow.windowID,
                pid: pid,
                bundleID: bundleID,
                appName: appName,
                title: displayTitle,
                frame: frame
            )
            result.append(info)
            scByID[scWindow.windowID] = scWindow
        }

        return WindowSnapshot(
            windows: result,
            scWindowsByID: scByID,
            canCaptureThumbnails: true
        )
    }

    private nonisolated static func fetchWindowsWithCGWindowList(
        myPID: pid_t,
        myBundleID: String?,
        runningApps: [pid_t: AppMetadata]
    ) -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var result: [WindowInfo] = []
        result.reserveCapacity(list.count)

        for entry in list {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let windowID = entry[kCGWindowNumber as String] as? CGWindowID else {
                continue
            }

            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha <= 0 {
                continue
            }

            let ownerName = entry[kCGWindowOwnerName as String] as? String ?? ""
            let meta = runningApps[pid]
            let bundleID = meta?.bundleID
            let appName = (meta?.localizedName?.isEmpty == false ? meta?.localizedName : nil) ?? ownerName

            if isExcluded(pid: pid, bundleID: bundleID, appName: appName, myPID: myPID, myBundleID: myBundleID) {
                continue
            }

            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  frame.width >= minWindowWidth,
                  frame.height >= minWindowHeight else {
                continue
            }

            let rawTitle = (entry[kCGWindowName as String] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let displayTitle = rawTitle.isEmpty ? appName : rawTitle
            guard !displayTitle.isEmpty else { continue }

            result.append(
                WindowInfo(
                    id: windowID,
                    pid: pid,
                    bundleID: bundleID,
                    appName: appName,
                    title: displayTitle,
                    frame: frame
                )
            )
        }

        return result
    }

    private nonisolated static func fetchPositiveAlphaWindowIDs() -> Set<CGWindowID> {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var ids = Set<CGWindowID>()
        ids.reserveCapacity(list.count)
        for entry in list {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let windowID = entry[kCGWindowNumber as String] as? CGWindowID else {
                continue
            }
            let alpha = entry[kCGWindowAlpha as String] as? Double ?? 1.0
            if alpha > 0 {
                ids.insert(windowID)
            }
        }
        return ids
    }

    private nonisolated static func isExcluded(
        pid: pid_t,
        bundleID: String?,
        appName: String,
        myPID: pid_t,
        myBundleID: String?
    ) -> Bool {
        if pid == myPID { return true }
        if let myBundleID, let bundleID, bundleID == myBundleID { return true }
        if let bundleID, excludedBundleIDs.contains(bundleID) { return true }
        if excludedAppNames.contains(appName) { return true }
        return false
    }

    // MARK: - Thumbnail Capture (Off Main Actor)

    private nonisolated static func captureThumbnail(for scWindow: SCWindow) async -> CGImage? {
        guard !Task.isCancelled else { return nil }

        let windowW = max(scWindow.frame.width, 1)
        let windowH = max(scWindow.frame.height, 1)
        let scale = min(cardPixelWidth / windowW, cardPixelHeight / windowH)
        let targetWidth = max(Int((windowW * scale).rounded()), 1)
        let targetHeight = max(Int((windowH * scale).rounded()), 1)

        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()
        config.width = targetWidth
        config.height = targetHeight
        config.showsCursor = false
        config.scalesToFit = true
        config.ignoreShadowsSingleWindow = true

        do {
            return try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            logger.debug("Thumbnail capture failed for window \(scWindow.windowID): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Accessibility Window Activation (Off Main Actor)

    private nonisolated static func activateWindowWithAX(_ target: WindowInfo) {
        let appElement = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)

        let matchedWindow = findMatchingAXWindow(in: appElement, for: target)

        if let axWindow = matchedWindow, isMinimized(axWindow) {
            let err = AXUIElementSetAttributeValue(
                axWindow,
                kAXMinimizedAttribute as CFString,
                false as CFTypeRef
            )
            if err != .success {
                logger.debug("Failed to un-minimize window \(target.id): AXError \(err.rawValue)")
            }
        }

        NSRunningApplication(processIdentifier: target.pid)?.activate(options: [])

        guard let axWindow = matchedWindow else { return }

        let raiseError = AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
        if raiseError != .success {
            logger.debug("Failed to raise window \(target.id): AXError \(raiseError.rawValue)")
        }

        let mainError = AXUIElementSetAttributeValue(
            axWindow,
            kAXMainAttribute as CFString,
            true as CFTypeRef
        )
        if mainError != .success {
            logger.debug("Failed to set main attribute on window \(target.id): AXError \(mainError.rawValue)")
        }
    }

    private nonisolated static func findMatchingAXWindow(
        in appElement: AXUIElement,
        for target: WindowInfo
    ) -> AXUIElement? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            appElement,
            kAXWindowsAttribute as CFString,
            &value
        )
        guard status == .success, let axWindows = value as? [AXUIElement], !axWindows.isEmpty else {
            return nil
        }

        // 1. Match by title first; if multiple windows share the same title, disambiguate by frame.
        var titleMatches: [AXUIElement] = []
        for axWindow in axWindows {
            if let axTitle = axStringAttribute(axWindow, kAXTitleAttribute as CFString),
               axTitle == target.title {
                titleMatches.append(axWindow)
            }
        }

        if titleMatches.count == 1 {
            return titleMatches[0]
        }
        if titleMatches.count > 1 {
            if let exact = titleMatches.first(where: { framesMatch(axFrame($0), target.frame) }) {
                return exact
            }
            return titleMatches[0]
        }

        // 2. Fall back to matching by frame within 2 pt (top-left origin).
        return axWindows.first { framesMatch(axFrame($0), target.frame) }
    }

    private nonisolated static func isMinimized(_ axWindow: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            axWindow,
            kAXMinimizedAttribute as CFString,
            &value
        )
        guard status == .success, let number = value as? Bool else {
            return false
        }
        return number
    }

    private nonisolated static func axStringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard status == .success else { return nil }
        return value as? String
    }

    private nonisolated static func axFrame(_ axWindow: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axWindow, kAXPositionAttribute as CFString, &posRef) == .success,
              let posVal = posRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              AXUIElementCopyAttributeValue(axWindow, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let sizeVal = sizeRef,
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }

        let axPos = unsafeBitCast(posVal, to: AXValue.self)
        let axSize = unsafeBitCast(sizeVal, to: AXValue.self)
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(axPos, .cgPoint, &origin),
              AXValueGetValue(axSize, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    private nonisolated static func framesMatch(_ lhs: CGRect?, _ rhs: CGRect) -> Bool {
        guard let lhs else { return false }
        return abs(lhs.origin.x - rhs.origin.x) <= frameMatchTolerance
            && abs(lhs.origin.y - rhs.origin.y) <= frameMatchTolerance
            && abs(lhs.size.width - rhs.size.width) <= frameMatchTolerance
            && abs(lhs.size.height - rhs.size.height) <= frameMatchTolerance
    }
}
