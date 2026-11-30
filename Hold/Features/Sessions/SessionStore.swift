import AppKit
import ApplicationServices
import ImageIO
import UniformTypeIdentifiers

/// Window sessions: save every open window (and every browser tab) as one named session,
/// then bring the whole setup back later: apps reopen, documents reopen, tabs come back,
/// and each window returns to where it was.

struct SessionWindow: Codable, Equatable {
    var bundleID: String?
    var appName: String
    var title: String
    /// Global, top-left origin (the same space as CGWindowList and Accessibility).
    var frame: CGRect
    /// File URL of the document the window shows, when the app reports one.
    var document: String?
    /// A JPEG of the window as it looked when saved (for the restore animation).
    var snapshot: String? = nil
}

struct SessionTab: Codable, Hashable {
    var url: String
    var title: String
}

struct BrowserWindowTabs: Codable, Hashable {
    var bundleID: String
    var tabs: [SessionTab]
}

struct WindowSession: Identifiable, Codable, Equatable, Hashable {
    func hash(into h: inout Hasher) { h.combine(id); h.combine(name) }

    var id = UUID()
    var name: String
    var createdAt = Date()
    var windows: [SessionWindow]
    var browserWindows: [BrowserWindowTabs] = []

    var tabCount: Int { browserWindows.reduce(0) { $0 + $1.tabs.count } }
    /// Distinct apps, most windows first.
    var bundleIDs: [String] {
        var counts: [String: Int] = [:]
        for w in windows { if let b = w.bundleID { counts[b, default: 0] += 1 } }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }
    /// "9 windows · 23 tabs".
    var summary: String {
        var parts = [windows.count == 1 ? "1 window" : "\(windows.count) windows"]
        if tabCount > 0 { parts.append(tabCount == 1 ? "1 tab" : "\(tabCount) tabs") }
        return parts.joined(separator: " · ")
    }
}

@MainActor final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [WindowSession] = []
    @Published private(set) var isSaving = false

    private let file = AppPaths.support.appendingPathComponent("sessions.json")
    private nonisolated static let snapDir: URL = {
        let d = AppPaths.support.appendingPathComponent("session-snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    init() { load() }

    // MARK: saving

    /// Captures everything on screen right now. Returns nil when there's nothing to save.
    /// `prefetched`: a window list taken a moment ago. Clear Desktop passes it so the apps can
    /// be hidden straight away; documents and tabs are still readable once they're hidden.
    func saveCurrent(from windowService: WindowService, name: String? = nil,
                     prefetched: [WindowInfo]? = nil, snapshots: [CGWindowID: CGImage] = [:]) async -> WindowSession? {
        guard !isSaving else { return nil }
        isSaving = true
        defer { isSaving = false }

        let me = Bundle.main.bundleIdentifier
        var wins: [WindowInfo]
        if let prefetched {
            wins = prefetched
        } else {
            await windowService.refresh()
            wins = windowService.windows
        }
        wins = wins.filter { $0.bundleID != me }
        guard !wins.isEmpty else { return nil }

        let keys = wins.map { ($0.id, $0.pid, $0.title) }
        let browsers = Set(wins.compactMap(\.bundleID)).filter { Browsers.kind(for: $0) != nil }
        let hasAX = Permissions.hasAccessibility

        // Read AX document URLs and browser tabs in parallel off the main actor with tight per-app timeouts.
        let docsTask = Task.detached(priority: .userInitiated) {
            hasAX ? await Self.documents(for: keys) : [:]
        }
        let tabsTask = Task.detached(priority: .userInitiated) {
            await Browsers.readTabs(of: Array(browsers))
        }

        let docs = await docsTask.value
        let tabs = await tabsTask.value

        let sid = UUID()
        var toWrite: [(CGImage, URL)] = []
        let windows: [SessionWindow] = wins.enumerated().map { i, w in
            var sw = SessionWindow(bundleID: w.bundleID, appName: w.appName, title: w.title, frame: w.frame, document: docs[w.id])
            if let img = snapshots[w.id] {
                let name = "\(sid.uuidString)-\(i).jpg"
                sw.snapshot = name
                toWrite.append((img, Self.snapDir.appendingPathComponent(name)))
            }
            return sw
        }

        // Write snapshot JPEGs concurrently before returning so an immediate restore always has them.
        if !toWrite.isEmpty {
            let writes = toWrite
            await Task.detached(priority: .userInitiated) {
                await withTaskGroup(of: Void.self) { group in
                    for (img, url) in writes {
                        group.addTask { Self.writeJPEG(img, to: url) }
                    }
                }
            }.value
        }

        let session = WindowSession(id: sid, name: name ?? Self.defaultName(for: wins.map(\.appName)),
                                    windows: windows, browserWindows: tabs)
        sessions.insert(session, at: 0)
        persist()
        return session
    }

    // MARK: snapshots

    /// The saved window pictures, ready for the restore animation (front-most = order 0).
    func shots(for s: WindowSession) async -> [SuckIntoNotch.Shot] {
        let items: [(Int, String, CGRect)] = s.windows.enumerated().compactMap { i, w in
            w.snapshot.map { (i, $0, w.frame) }
        }
        guard !items.isEmpty else { return [] }
        let dir = Self.snapDir
        return await Task.detached(priority: .userInitiated) {
            items.compactMap { i, name, frame -> SuckIntoNotch.Shot? in
                let url = dir.appendingPathComponent(name)
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
                return SuckIntoNotch.Shot(windowID: CGWindowID(i), image: img, frame: frame, order: i)
            }
        }.value
    }

    private nonisolated static func writeJPEG(_ img: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        CGImageDestinationFinalize(dest)
    }

    /// Saves, then hides every app in the session so the desktop is clear.
    func saveAndClear(from windowService: WindowService) async -> WindowSession? {
        let wins = await windowService.fetchMovableOnScreenWindows()
        guard let s = await saveCurrent(from: windowService, prefetched: wins) else { return nil }
        await windowService.hideWindows(wins)
        return s
    }

    /// Hides every regular app's windows without blocking the main thread.
    static func clearDesktop() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.hideOtherApplications(nil)
        let me = getpid()
        let pids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated && !$0.isHidden }
            .map(\.processIdentifier)
        guard !pids.isEmpty else { return }
        let axTrusted = Permissions.hasAccessibility
        Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 120_000_000)
            await withTaskGroup(of: Void.self) { group in
                for pid in pids {
                    group.addTask {
                        guard let app = NSRunningApplication(processIdentifier: pid),
                              !app.isTerminated, !app.isHidden else { return }
                        let hid = app.hide()
                        if !hid, axTrusted {
                            let appEl = AXUIElementCreateApplication(pid)
                            AXUIElementSetMessagingTimeout(appEl, 0.25)
                            AXUIElementSetAttributeValue(appEl, kAXHiddenAttribute as CFString, true as CFTypeRef)
                        }
                    }
                }
            }
        }
    }

    // MARK: restoring

    func restore(_ s: WindowSession) {
        let ws = NSWorkspace.shared
        let byApp = Dictionary(grouping: s.windows.filter { $0.bundleID != nil }, by: { $0.bundleID! })

        var runningPIDs: [pid_t] = []
        for (bundleID, windows) in byApp {
            guard let appURL = ws.urlForApplication(withBundleIdentifier: bundleID) else { continue }
            let docs = windows.compactMap { $0.document.flatMap(URL.init(string:)) }.filter(\.isFileURL)
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
            if let running {
                running.unhide()
                runningPIDs.append(running.processIdentifier)
            }
            if !docs.isEmpty {
                ws.open(docs, withApplicationAt: appURL, configuration: cfg, completionHandler: nil)
            } else if running == nil, Browsers.kind(for: bundleID) == nil {
                ws.openApplication(at: appURL, configuration: cfg, completionHandler: nil)
            }
        }

        // Immediately un-minimize any windows that were hidden via the kAXMinimizedAttribute fallback
        // so they appear right underneath the landing restore animation.
        if !runningPIDs.isEmpty {
            let pids = runningPIDs
            Task.detached(priority: .userInitiated) {
                await WindowService.unminimizeWindows(for: pids)
            }
        }

        // Tabs: skip anything already open, so restoring twice doesn't duplicate.
        let browserWindows = s.browserWindows
        Task.detached {
            await Browsers.reopen(browserWindows)
        }

        // Put windows back where they were once the apps have had a moment to open them.
        let plan: [(String, [SessionWindow])] = byApp.map { ($0.key, $0.value) }
        for delay in [0.45, 1.8] {
            after(delay) {
                let targets: [(pid_t, [SessionWindow])] = plan.compactMap { bundleID, wins in
                    NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first.map { ($0.processIdentifier, wins) }
                }
                guard Permissions.hasAccessibility else { return }
                Task.detached { Self.place(targets) }
            }
        }
    }

    // MARK: editing

    func remove(_ id: UUID) {
        let names = sessions.first { $0.id == id }?.windows.compactMap(\.snapshot) ?? []
        sessions.removeAll { $0.id == id }
        persist()
        let dir = Self.snapDir
        Task.detached(priority: .utility) {
            for n in names { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
        }
    }

    /// Whether every app in the session is already running (just hidden), so the real
    /// windows will be back the instant they're un-hidden.
    func allRunning(_ s: WindowSession) -> Bool {
        s.bundleIDs.allSatisfy { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }

    /// Brings the session's front-most app forward once everything is back.
    func focusFront(of s: WindowSession) {
        guard let b = s.windows.first?.bundleID,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: b).first else { return }
        app.activate(options: [])
    }

    func rename(_ id: UUID, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[i].name = n
        persist()
    }

    // MARK: persistence

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return }
        sessions = (try? JSONDecoder().decode([WindowSession].self, from: data)) ?? []
    }

    private func persist() {
        let snapshot = sessions
        let url = file
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }

    private static func defaultName(for apps: [String]) -> String {
        var counts: [String: Int] = [:]
        for a in apps { counts[a, default: 0] += 1 }
        let top = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        let f = DateFormatter()
        f.dateFormat = "EEE h:mm a"
        let head = top.prefix(2).joined(separator: ", ")
        let more = top.count > 2 ? " +\(top.count - 2)" : ""
        return "\(head)\(more) · \(f.string(from: Date()))"
    }

    // MARK: Accessibility helpers (off the main thread)

    private nonisolated static func axWindows(_ pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    private nonisolated static func axString(_ el: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }

    /// Which document each window shows, matched by title, queried concurrently per PID.
    private nonisolated static func documents(for keys: [(CGWindowID, pid_t, String)]) async -> [CGWindowID: String] {
        let grouped = Dictionary(grouping: keys, by: { $0.1 })
        return await withTaskGroup(of: [CGWindowID: String].self) { group in
            for (pid, list) in grouped {
                group.addTask {
                    var local: [CGWindowID: String] = [:]
                    for ax in axWindows(pid) {
                        AXUIElementSetMessagingTimeout(ax, 0.25)
                        guard let doc = axString(ax, kAXDocumentAttribute as String),
                              let title = axString(ax, kAXTitleAttribute as String),
                              let match = list.first(where: { $0.2 == title }) else { continue }
                        local[match.0] = doc
                    }
                    return local
                }
            }
            var out: [CGWindowID: String] = [:]
            for await part in group {
                for (k, v) in part { out[k] = v }
            }
            return out
        }
    }

    /// Moves and resizes each app's windows back. Same title wins; the rest pair up in order.
    private nonisolated static func place(_ targets: [(pid_t, [SessionWindow])]) {
        for (pid, saved) in targets {
            var free = axWindows(pid)
            var pending: [SessionWindow] = []
            for w in saved {
                if let i = free.firstIndex(where: { axString($0, kAXTitleAttribute as String) == w.title }) {
                    move(free.remove(at: i), to: w.frame)
                } else {
                    pending.append(w)
                }
            }
            for (ax, w) in zip(free, pending) { move(ax, to: w.frame) }
        }
    }

    private nonisolated static func move(_ ax: AXUIElement, to frame: CGRect) {
        AXUIElementSetMessagingTimeout(ax, 0.25)
        // Un-minimize if this window was hidden via the kAXMinimizedAttribute fallback.
        var minimizedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(ax, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
           let isMinimized = minimizedRef as? Bool, isMinimized {
            AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, false as CFTypeRef)
        }
        var origin = frame.origin
        var size = frame.size
        if let p = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(ax, kAXPositionAttribute as CFString, p) }
        if let s = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(ax, kAXSizeAttribute as CFString, s) }
    }
}

/// Reading and reopening browser tabs over AppleScript. macOS asks once per browser
/// ("Hold wants to control Safari"); if that's declined, restore falls back to opening the links.
enum Browsers {
    enum Kind { case safari, chromium, arc }

    static func kind(for bundleID: String) -> Kind? {
        switch bundleID {
        case "com.apple.Safari", "com.apple.SafariTechnologyPreview": return .safari
        case "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi",
             "com.operasoftware.Opera", "org.chromium.Chromium": return .chromium
        case "company.thebrowser.Browser": return .arc
        default: return nil
        }
    }

    /// Every window's tabs, for each running browser given, read concurrently.
    static func readTabs(of bundleIDs: [String]) async -> [BrowserWindowTabs] {
        guard !bundleIDs.isEmpty else { return [] }
        return await withTaskGroup(of: [BrowserWindowTabs].self) { group in
            for id in bundleIDs {
                guard let kind = kind(for: id) else { continue }
                group.addTask {
                    let titleProp = kind == .safari ? "name" : "title"
                    let script = """
                    set TB to ASCII character 9
                    set NL to ASCII character 10
                    set out to ""
                    tell application id "\(id)"
                        repeat with w in windows
                            try
                                repeat with t in tabs of w
                                    try
                                        set out to out & (URL of t as text) & TB & (\(titleProp) of t as text) & NL
                                    end try
                                end repeat
                            end try
                            set out to out & "@@" & NL
                        end repeat
                    end tell
                    return out
                    """
                    guard let text = osascript(script) else { return [] }
                    var local: [BrowserWindowTabs] = []
                    for block in text.components(separatedBy: "@@\n") {
                        let tabs: [SessionTab] = block.split(separator: "\n").compactMap { line in
                            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
                            guard let u = parts.first, u.hasPrefix("http") || u.hasPrefix("file:") else { return nil }
                            return SessionTab(url: u, title: parts.count > 1 ? parts[1] : u)
                        }
                        if !tabs.isEmpty { local.append(BrowserWindowTabs(bundleID: id, tabs: tabs)) }
                    }
                    return local
                }
            }
            var out: [BrowserWindowTabs] = []
            for await part in group { out.append(contentsOf: part) }
            return out
        }
    }

    /// Reopens saved browser windows with their tabs, skipping tabs that are already open.
    static func reopen(_ windows: [BrowserWindowTabs]) async {
        guard !windows.isEmpty else { return }
        let ids = Array(Set(windows.map(\.bundleID)))
        let running = Set(ids.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty })
        let openNow = Set(await readTabs(of: Array(running)).flatMap { $0.tabs.map(\.url) })

        for w in windows {
            let urls = w.tabs.map(\.url).filter { !openNow.contains($0) }
            guard !urls.isEmpty else { continue }
            let q = urls.map(quote)
            let script: String?
            switch kind(for: w.bundleID) {
            case .safari?:
                script = """
                tell application id "\(w.bundleID)"
                    make new document with properties {URL:\(q[0])}
                    tell window 1
                        \(q.dropFirst().map { "make new tab at end of tabs with properties {URL:\($0)}" }.joined(separator: "\n            "))
                    end tell
                end tell
                """
            case .chromium?:
                script = """
                tell application id "\(w.bundleID)"
                    set w to make new window
                    set URL of active tab of w to \(q[0])
                    tell w
                        \(q.dropFirst().map { "make new tab at end of tabs with properties {URL:\($0)}" }.joined(separator: "\n            "))
                    end tell
                end tell
                """
            default:
                script = nil
            }
            if let script, osascript(script) != nil { continue }
            // No AppleScript (Arc, or permission declined): hand the links to the browser.
            let links = urls.compactMap(URL.init(string:))
            DispatchQueue.main.async {
                guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: w.bundleID) else { return }
                NSWorkspace.shared.open(links, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
            }
        }
    }

    private static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Runs AppleScript through osascript with a short timeout. Nil on any failure.
    private static func osascript(_ source: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(2.5)
        while p.isRunning && Date() < deadline { usleep(20_000) }
        if p.isRunning { p.terminate(); return nil }
        guard p.terminationStatus == 0 else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}
