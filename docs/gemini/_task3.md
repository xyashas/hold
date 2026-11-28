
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
{{THEME}}
```

## The stubs you're replacing (show the exact API)

### `Hold/Features/Search/FuzzyMatch.swift`
```swift
{{FUZZY}}
```

### `Hold/Permissions/Permissions.swift`
```swift
{{PERMS}}
```

### `Hold/Onboarding/OnboardingView.swift`
```swift
{{ONBOARD}}
```

### `Hold/Settings/SettingsView.swift`
```swift
{{SETTINGSVIEW}}
```

Output all five files in full.
