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

If you have access to the GitHub repo instead, commit on a branch named `gemini/search-onboarding-settings` and open a pull request into `main` with the same notes in the description.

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

# Your task: Gemini task 3, search ranking + onboarding + settings + permissions

You own five files:
- **`Hold/Features/Search/FuzzyMatch.swift`**
- **`HoldTests/FuzzyMatchTests.swift`**
- **`Hold/Permissions/Permissions.swift`**
- **`Hold/Onboarding/OnboardingView.swift`**
- **`Hold/Settings/SettingsView.swift`**

## Design system (for the two views)
Hold is black and violet, like the notch. Use the tokens from `Theme.swift` (shown below) and don't hard-code other colours. Use SF Pro, the system font. Titles get tight tracking (`.tracking(-0.4)` on large text). Use continuous rounded corners. Motion is calm springs; respect Reduce Motion.

## A. FuzzyMatch (pure Foundation; it's compiled into the unit test target too)
`static func score(_ query: String, _ candidate: String) -> Int?`
- Case-insensitive and diacritic-insensitive (`folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)`).
- Return `nil` if there's no match. Higher scores are better.
- Tiers, each strictly above the next:
  1. **exact**
  2. **prefix**
  3. **word-start** (the query starts a word: after a space, `-`, `_`, `/`, `.`, or a camelCase boundary)
  4. **substring**
  5. **fuzzy subsequence**: every query character appears in order. Score it by contiguity and word-start hits, and penalize gaps and late first matches.
- Inside a tier, shorter candidates score higher. A multi-word query (`"inv mar"`) matches when every word matches somewhere; the score is the sum.
- **Performance:** candidates can be long (up to 2,000 chars). One call must take under 20 µs for a 30-char candidate and under 200 µs for a 2,000-char one. Iterate `unicodeScalars` or `utf16` arrays, not `String.Index` loops with `distance`. 2,000 items × 3 fields must rank in under 16 ms.
- Write thorough XCTests in `HoldTests/FuzzyMatchTests.swift`: tier ordering, diacritics, multi-word, no match, empty query (returns 0), long-candidate performance (`measure {}`). The test target compiles **only** `FuzzyMatch.swift` plus your test file and does **not** `@testable import Hold`. Reference `FuzzyMatch` directly.

## B. Permissions (keep the stub's API)
- `hasAccessibility` → `AXIsProcessTrusted()`.
- `promptAccessibility()` → `AXIsProcessTrustedWithOptions` with the prompt option. Use the string key `"AXTrustedCheckOptionPrompt"`, not the global `kAXTrustedCheckOptionPrompt`, to avoid Swift 6 concurrency warnings.
- `hasScreenRecording` → `CGPreflightScreenCaptureAccess()`.
- `requestScreenRecording()` → `CGRequestScreenCaptureAccess()`.
- The `open…Settings()` functions use the `x-apple.systempreferences:` URLs. On macOS 15+, also try the newer `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility` form if the old one fails to open.

## C. OnboardingView (keep the struct name and the init: `events`, `settings`, `onFinish`)
Claude hosts it in a borderless-looking, titled, 560 × 620 window with a black background.
1. **Hero:** the Hold mark (a 96 pt rounded violet square with two notches cut from the top and bottom middle so the negative space reads as an H, drawn with SwiftUI shapes using `Theme.accentGradient`), the title "Welcome to Hold" (30 pt bold), and the subtitle "Everything you need, one hold away." (15 pt, `label2`).
2. **Permission cards**, which update live by polling every 1 s while visible:
   - **Accessibility**: "Paste back, paste in order, and the hold gesture." Button "Allow…" calls `Permissions.promptAccessibility()` and then `Permissions.openAccessibilitySettings()`.
   - **Screen Recording**: "Live thumbnails of your windows." Button "Allow…" calls `requestScreenRecording()`.
   - When a card's permission is granted, show a green `checkmark.circle.fill` that pops in with `Theme.Motion.pop`. Card style: `Theme.cardFill`, radius 14, 1 px `Color.white.opacity(0.08)` border.
   - Note under the cards (12 pt, `label3`): "Hold works on your Mac only. Nothing you copy ever leaves it."
3. **Try it:** a row with two big `Keycap`s showing `settings.trigger.symbols` (size 44) and the text "Hold \(settings.trigger.label) anywhere". When `events.holdCount` increases, the keycaps press down (scale 0.92 → 1), the text becomes "That's Hold." in `Theme.success`, and a subtle violet glow blooms behind the keys.
4. **Footer:** a primary "Start using Hold" button (a capsule filled with `Theme.accentGradient`, white 14 pt semibold text) that sets `settings.onboardingDone = true` and calls `onFinish()`. The button is always enabled; permissions are optional.

## D. SettingsView (keep the struct name and the init: `settings`, `clipboard`)
Claude hosts it in a standard titled 560 × 480 window, using the system appearance. Build a native-looking settings screen: a `TabView` with three tabs.
- **General:**
  - Trigger picker (`TriggerKeys.allCases`, showing `label`)
  - "Hover over the notch to open"
  - "Show a toast when something is copied"
  - "Launch at login"
- **Clipboard:**
  - History limit picker (`AppSettings.historyLimitOptions`, 0 = "Unlimited")
  - **Excluded apps:** an editable list of `settings.excludedBundleIDs` showing each app's icon and name (`NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`), with − to remove. A "+" menu lists the currently running regular apps (`NSWorkspace.shared.runningApplications` where `activationPolicy == .regular`) to add one, and "Reset to defaults" restores `AppSettings.defaultExcludedApps`.
  - "Clear history…" with a confirmation `.alert`, calling `clipboard.clear(keepPinned: true)`.
  - A line showing `"\(clipboard.items.count) items kept"`.
- **Permissions:** the same two live-status rows as onboarding, with "Open System Settings" buttons.

## Contract file: `Hold/Core/Theme.swift`
```swift
// CONTRACT FILE — owned by Claude. The only place colours and motion values live.
// Sizes are the launch film's 1080p pixel values converted to real points (×0.75).
import SwiftUI

enum Theme {
    // Colour
    static let accent = Color(hex: 0x7C6CFF)
    static let accentTop = Color(hex: 0xA596FF)
    static let accentBottom = Color(hex: 0x5A3FF0)
    static let accentGradient = LinearGradient(colors: [accentTop, accentBottom], startPoint: .top, endPoint: .bottom)
    static let selection = Color(hex: 0x4F8CFF)
    static let success = Color(hex: 0x34C759)
    static let warning = Color(hex: 0xFFCC00)
    static let danger = Color(hex: 0xFF453A)
    static let highlight = Color(hex: 0xFFD60A)

    static let label1 = Color.white.opacity(0.96)
    static let label2 = Color.white.opacity(0.62)
    static let label3 = Color.white.opacity(0.36)

    static let cardFill = Color.white.opacity(0.06)
    static let fieldFill = Color.white.opacity(0.075)
    static let tabFill = Color.white.opacity(0.10)
    static let separator = Color.white.opacity(0.09)

    // Notch surface
    enum Notch {
        static let earOpen: CGFloat = 10
        static let radiusPeek: CGFloat = 20
        static let radiusOpen: CGFloat = 26
        static let openWidth: CGFloat = 840
        static let openHeight: CGFloat = 500
    }

    // Motion
    enum Motion {
        static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        /// Open from the notch: spring(response 0.45, damping 0.72).
        static var open: Animation { reduce ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.72) }
        /// Close back into the notch.
        static var close: Animation { reduce ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.45) }
        static let contentIn = Animation.easeOut(duration: 0.32)
        static let contentOut = Animation.easeOut(duration: 0.14)
        /// Ease-out quint, used for rows and cards.
        static let quint = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.5)
        /// Back-ease pop for badges.
        static let pop = Animation.spring(response: 0.32, dampingFraction: 0.55)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Rows and cards rise in with a stagger when the panel content appears.
struct StaggerIn: ViewModifier {
    let index: Int
    let on: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 18)
            .animation(Theme.Motion.quint.delay(Double(min(index, 10)) * 0.045), value: on)
    }
}

/// Small physical-looking key cap (⌥, ⌘, ↩ …).
struct Keycap: View {
    let label: String
    var size: CGFloat = 20

    var body: some View {
        Text(label)
            .font(.system(size: size * 0.52, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.label2)
            .padding(.horizontal, size * 0.28)
            .frame(minWidth: size, minHeight: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .shadow(color: .black.opacity(0.5), radius: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
            )
    }
}
```

## The stubs you're replacing (show the exact API)

### `Hold/Features/Search/FuzzyMatch.swift`
```swift
// OWNER: Gemini task 3 (this is Claude's working stub — replace the body, keep the signature).
// Pure Swift: this file is also compiled into the test target, so it must import only Foundation.
import Foundation

enum FuzzyMatch {
    /// Scores how well `query` matches `candidate`. nil = no match; higher = better.
    /// Ranking: prefix > word-start > substring > fuzzy subsequence. Case- and diacritic-insensitive.
    static func score(_ query: String, _ candidate: String) -> Int? {
        let q = query.lowercased()
        let c = candidate.lowercased()
        if q.isEmpty { return 0 }
        if c.hasPrefix(q) { return 300 }
        if c.contains(q) { return 200 }
        return nil
    }
}
```

### `Hold/Permissions/Permissions.swift`
```swift
// OWNER: Gemini task 3 (this is Claude's working stub — keep every public signature).
import AppKit
import ApplicationServices

@MainActor enum Permissions {
    /// Needed for paste-back, paste-in-order, the hold gesture and raising exact windows.
    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Shows the system Accessibility prompt (once per app identity).
    static func promptAccessibility() {
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    /// Needed for live window thumbnails and window titles.
    static var hasScreenRecording: Bool { CGPreflightScreenCaptureAccess() }

    static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openScreenRecordingSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    private static func open(_ s: String) {
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }
}
```

### `Hold/Onboarding/OnboardingView.swift`
```swift
// OWNER: Gemini task 3 (this is Claude's working stub — keep the struct name and init parameters).
import SwiftUI

/// First-launch window: permissions + "hold ⌥⌘ now" tip. Hosted by Claude in a 560×620 window.
struct OnboardingView: View {
    @ObservedObject var events: GestureEvents
    @ObservedObject var settings: AppSettings
    var onFinish: () -> Void

    @State private var ax = Permissions.hasAccessibility
    @State private var sr = Permissions.hasScreenRecording
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 18) {
            Text("Welcome to Hold").font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.label1)
            row("Accessibility", "Paste, paste in order, and the hold gesture.", ax) { Permissions.promptAccessibility(); Permissions.openAccessibilitySettings() }
            row("Screen Recording", "Live window thumbnails.", sr) { Permissions.requestScreenRecording(); Permissions.openScreenRecordingSettings() }
            Text(events.holdCount > 0 ? "Nice. That's Hold." : "Now hold \(settings.trigger.label)")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(events.holdCount > 0 ? Theme.success : Theme.label2)
            Button("Done") { settings.onboardingDone = true; onFinish() }
        }
        .padding(32)
        .frame(width: 560, height: 620)
        .background(Color.black)
        .onReceive(tick) { _ in ax = Permissions.hasAccessibility; sr = Permissions.hasScreenRecording }
    }

    private func row(_ title: String, _ detail: String, _ ok: Bool, _ action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.label1)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.label2)
            }
            Spacer()
            if ok { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success) } else { Button("Allow", action: action) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardFill))
    }
}
```

### `Hold/Settings/SettingsView.swift`
```swift
// OWNER: Gemini task 3 (this is Claude's working stub — keep the struct name and init parameters).
import SwiftUI

/// Settings window content. Hosted by Claude in a 560×480 window.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardStore

    var body: some View {
        Form {
            Picker("Open Hold by holding", selection: $settings.trigger) {
                ForEach(TriggerKeys.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Hover over the notch to open", isOn: $settings.hoverToPeek)
            Toggle("Show a toast when something is copied", isOn: $settings.copyToasts)
            Toggle("Launch at login", isOn: $settings.launchAtLogin)
            Picker("Keep clipboard items", selection: $settings.historyLimit) {
                ForEach(AppSettings.historyLimitOptions, id: \.self) { Text($0 == 0 ? "Unlimited" : "\($0)").tag($0) }
            }
            Button("Clear history (keeps pinned)") { clipboard.clear(keepPinned: true) }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 480)
    }
}
```

Output all five files in full.
