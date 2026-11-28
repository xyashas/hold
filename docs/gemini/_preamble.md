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

If you have access to the GitHub repo instead, commit on a branch named `gemini/{{BRANCH}}` and open a pull request into `main` with the same notes in the description.

## Contract files (read-only for you)

### `Hold/Core/Models.swift`
```swift
{{MODELS}}
```

### `Hold/Core/AppSettings.swift`
```swift
{{SETTINGS}}
```
