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

If you have access to the GitHub repo instead, commit on a branch named `gemini/clipboard-engine` and open a pull request into `main` with the same notes in the description.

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

# Your task: Gemini task 1, the clipboard engine

You own **`Hold/Features/Clipboard/ClipboardStore.swift`** and **`Hold/Features/Clipboard/ClipboardMonitor.swift`**. Together they make Hold's clipboard history, which powers the Clipboard tab, search, paste-back and the paste-in-order tray.

## How Claude's code uses yours
- `AppState` creates `let clipboard = ClipboardStore()` and `let monitor = ClipboardMonitor(store: clipboard)`.
- It sets `monitor.isExcluded = { bundleID in settings.excludedBundleIDs.contains(bundleID) }`, then `monitor.onCapture = { item in … }`, then calls `monitor.start()`.
- `clipboard.limit` is set from `AppSettings.historyLimit` (0 = unlimited) and updated live.
- The panel lists `clipboard.items` (newest first) and observes `objectWillChange`.
- To paste, Claude calls `let cc = clipboard.write(item)`, then `monitor.ignore(changeCount: cc)`, then sends ⌘V. Paste-in-order does the same once per ⌘V. **Anything `write` puts on the pasteboard must never come back as a new capture.**
- Rows call `clipboard.image(for:)` for thumbnails (it must be fast and cached) and `clipboard.fileURLs(for:)`.
- The UI also calls `togglePin`, `remove` and `clear(keepPinned:)`.

## Requirements

### ClipboardMonitor
1. Poll `NSPasteboard.general.changeCount` every 0.4 s on a `Timer` added to `RunLoop.main` in `.common` mode, with tolerance 0.1. There's no public change notification. Do nothing else while idle; target idle CPU under 0.3%.
2. Skip the change if:
   - its changeCount is in the ignore set (remove it from the set when matched), or
   - it carries `.holdInternal`, `.concealed`, `.transient` or `.autoGenerated` (password managers set these), or
   - `isExcluded(frontmostApp.bundleIdentifier)` is true.
3. Read in this priority order:
   1. **file URLs** (`readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])`) → `.file` with bookmark data and names.
   2. **a single web URL** (string that parses as http/https/mailto with no spaces, or the `.URL` type) → `.link`.
   3. **text** (`.string`; if only `.rtf` or `.html` exist, extract the plain string) → `.text`. Skip whitespace-only text. Truncate stored text to 1 MB.
   4. **images** (`.png`, `.tiff`, or anything `NSImage(pasteboard:)` reads) → encode PNG **off the main thread**, downscale so the longest side is at most 4096 px, write to `AppPaths.images/<uuid>.png` → `.image`.
4. `contentHash` = SHA-256 hex (CryptoKit) of the canonical content: the text, the URL string, the joined file paths, or the PNG bytes. That way the store de-duplicates across launches.
5. Set `sourceBundleID` and `sourceAppName` from `NSWorkspace.shared.frontmostApplication`.
6. Call `store.add(item)` first, then `onCapture?(item)`, both on the main actor. With async image encoding, call them when the encoding finishes. Drop the result if a newer change arrived and was already handled, so items never arrive out of order.

### ClipboardStore
1. Persist to `<directory>/clipboard.json`, with debounced, atomic writes **on a background queue**. Load synchronously in `init`. If the JSON is corrupt, move it aside to `clipboard.corrupt-<date>.json` and start empty. Never crash on bad data.
2. `add`: de-duplicate by `contentHash`. If the hash matches, move the existing item to the top, keep its `id` and `pinned`, and update `createdAt`, `sourceBundleID` and `sourceAppName`. Keep `items` sorted newest first.
3. `limit` trims the oldest **unpinned** items beyond the limit, deleting their PNG files. Pinned items never count and never expire.
4. `remove`, `togglePin` and `clear(keepPinned:)` delete image blobs for items that leave. `clear` also deletes orphaned PNGs in `AppPaths.images` that no item references.
5. `image(for:)` returns a cached `NSImage`. Use an `NSCache` capped around 60 MB. If it isn't cached, load synchronously only when the file is under 2 MB; otherwise return nil and load it asynchronously, then fire `objectWillChange` so the row re-renders.
6. `write(_:to:)`:
   - `.text` → an `NSPasteboardItem` with `.string`.
   - `.link` → `.string` + `.URL`.
   - `.image` → PNG + TIFF data.
   - `.file` → resolved file URLs, skipping any that no longer exist.
   - **Every** written pasteboard item also carries `.holdInternal` = `"1"`.
   - Return `pasteboard.changeCount` after writing.
7. Handle 2,000 items with zero UI jank: `add` must return in under 2 ms on the main actor.

## The stub you're replacing (shows the exact API)

### `Hold/Features/Clipboard/ClipboardStore.swift`
```swift
// OWNER: Gemini task 1 (this is Claude's working stub — replace the body, keep every public signature).
import AppKit

/// Holds clipboard history, persists it, and writes items back to the pasteboard.
@MainActor final class ClipboardStore: ObservableObject {
    /// Newest first.
    @Published private(set) var items: [ClipItem] = []

    /// Max unpinned items kept. 0 = unlimited.
    var limit: Int = 500 { didSet { trim(); save() } }

    private let fileURL: URL
    private var imageCache: [String: NSImage] = [:]

    init(directory: URL = AppPaths.support) {
        fileURL = directory.appendingPathComponent("clipboard.json")
        load()
    }

    /// Adds an item. If an item with the same `contentHash` exists, it moves to the top instead
    /// (keeping its id and pinned state).
    func add(_ item: ClipItem) {
        var new = item
        if !item.contentHash.isEmpty, let i = items.firstIndex(where: { $0.contentHash == item.contentHash }) {
            new.id = items[i].id
            new.pinned = items[i].pinned
            items.remove(at: i)
        }
        items.insert(new, at: 0)
        trim()
        save()
    }

    func remove(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let gone = items.remove(at: i)
        deleteBlob(of: gone)
        save()
    }

    func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        save()
    }

    func clear(keepPinned: Bool = true) {
        let (keep, drop) = (items.filter { keepPinned && $0.pinned }, items.filter { !(keepPinned && $0.pinned) })
        drop.forEach(deleteBlob)
        items = keep
        save()
    }

    func imageURL(for item: ClipItem) -> URL? {
        guard let name = item.imageFileName else { return nil }
        return AppPaths.images.appendingPathComponent(name)
    }

    func image(for item: ClipItem) -> NSImage? {
        guard let name = item.imageFileName else { return nil }
        if let hit = imageCache[name] { return hit }
        guard let url = imageURL(for: item), let img = NSImage(contentsOf: url) else { return nil }
        imageCache[name] = img
        return img
    }

    func fileURLs(for item: ClipItem) -> [URL] {
        item.fileBookmarks.compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }

    /// Writes the item to the pasteboard, tagged `.holdInternal`. Returns the changeCount after writing.
    @discardableResult
    func write(_ item: ClipItem, to pasteboard: NSPasteboard = .general) -> Int {
        pasteboard.clearContents()
        switch item.kind {
        case .text, .link:
            let p = NSPasteboardItem()
            p.setString(item.text ?? "", forType: .string)
            if item.kind == .link, let s = item.text { p.setString(s, forType: .URL) }
            p.setString("1", forType: .holdInternal)
            pasteboard.writeObjects([p])
        case .image:
            if let img = image(for: item) { pasteboard.writeObjects([img]) }
        case .file:
            pasteboard.writeObjects(fileURLs(for: item) as [NSURL])
        }
        return pasteboard.changeCount
    }

    // MARK: private

    private func trim() {
        guard limit > 0 else { return }
        var unpinned = 0
        var kept: [ClipItem] = []
        for it in items {
            if it.pinned { kept.append(it); continue }
            unpinned += 1
            if unpinned <= limit { kept.append(it) } else { deleteBlob(of: it) }
        }
        items = kept
    }

    private func deleteBlob(of item: ClipItem) {
        if let url = imageURL(for: item) { try? FileManager.default.removeItem(at: url) }
        if let n = item.imageFileName { imageCache[n] = nil }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ClipItem].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
```

### `Hold/Features/Clipboard/ClipboardMonitor.swift`
```swift
// OWNER: Gemini task 1 (this is Claude's working stub — replace the body, keep every public signature).
import AppKit
import CryptoKit

/// Watches the system pasteboard and turns each new copy into a `ClipItem`.
@MainActor final class ClipboardMonitor {
    /// Called on the main actor after an item has been added to the store.
    var onCapture: ((ClipItem) -> Void)?
    /// Return true to skip copies made while this app (bundle id) is frontmost.
    var isExcluded: (String?) -> Bool = { _ in false }

    private let store: ClipboardStore
    private var timer: Timer?
    private var lastChange = NSPasteboard.general.changeCount
    private var ignored: Set<Int> = []

    init(store: ClipboardStore) {
        self.store = store
    }

    func start() {
        guard timer == nil else { return }
        lastChange = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Call right after Hold writes to the pasteboard so that change is not captured.
    func ignore(changeCount: Int) {
        ignored.insert(changeCount)
    }

    private func poll() {
        let pb = NSPasteboard.general
        let cc = pb.changeCount
        guard cc != lastChange else { return }
        lastChange = cc
        if ignored.remove(cc) != nil { return }

        let types = pb.types ?? []
        if types.contains(.holdInternal) || types.contains(.concealed) || types.contains(.transient) || types.contains(.autoGenerated) { return }

        let app = NSWorkspace.shared.frontmostApplication
        if isExcluded(app?.bundleIdentifier) { return }

        guard var item = read(pb) else { return }
        item.sourceBundleID = app?.bundleIdentifier
        item.sourceAppName = app?.localizedName
        store.add(item)
        onCapture?(item)
    }

    private func read(_ pb: NSPasteboard) -> ClipItem? {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            let marks = urls.compactMap { try? $0.bookmarkData() }
            return ClipItem(kind: .file, fileBookmarks: marks, fileNames: urls.map(\.lastPathComponent),
                            contentHash: Self.hash(urls.map(\.path).joined(separator: "\n")))
        }
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            let isLink = !trimmed.contains(" ") && (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"))
            return ClipItem(kind: isLink ? .link : .text, text: s, contentHash: Self.hash(s))
        }
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let name = UUID().uuidString + ".png"
            do { try png.write(to: AppPaths.images.appendingPathComponent(name)) } catch { return nil }
            return ClipItem(kind: .image, imageFileName: name, contentHash: Self.hash(png))
        }
        return nil
    }

    private static func hash(_ s: String) -> String { hash(Data(s.utf8)) }
    private static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}
```

Output both files in full.
