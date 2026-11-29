# Hold

**Hold everything.** A native Mac app that lives in the notch. Hold **⌥⌘** and a black panel grows out of the notch:

- **Find it:** jump to any open window.
- **Hold it:** everything you copy is kept. Copy a few things in a row and **Collect** starts by itself: each ⌘V pastes the next thing you copied, in order. (Or start it by hand with ⌘K.)
- **Grab it:** press **⌥⌘G** from anywhere, drag a box over any text on screen (images, videos, locked PDFs, QR codes) and it's copied. Read on-device with Vision.
- **Act on it:** copy an address, phone number, email, date, colour, sum or JSON and Hold offers the next step right in the notch: Directions, Call, Add to Calendar, the answer, RGB, formatted JSON. **⌘↩** runs it from the panel.
- **Save your setup:** ⌘S saves every open window and browser tab as a session (⌘⇧S also clears the desktop). Restore it later and apps, documents and tabs come back, each window where it was.
- **Send it:** drop files on the notch to hold them, then drag them out into any app.

Status: **v0.1, in production.** Built in public.

## Try it

The easiest way is to download a build. Every push builds on a macOS runner:

1. Open **Actions → Build → the latest green run → Artifacts → `Hold-app`**, then unzip it.
2. Move `Hold.app` to **Applications**. The build is unsigned, so the first time, **right-click → Open**.
3. Allow **Accessibility** (paste, paste in order, the hold gesture) and **Screen Recording** (window thumbnails) when Hold asks.

> Each new unsigned build counts as a new app to macOS, so you may need to re-allow the permissions after updating. A Developer ID–signed build fixes this later.

To build from source on a Mac (Xcode 16+, macOS 14+):

```sh
brew install xcodegen
xcodegen
open Hold.xcodeproj   # then ⌘R
```

## How it's put together

| Area | Files | Owner |
|---|---|---|
| Contracts (shared types, settings, theme) | `Hold/Core/*` | Claude |
| Notch surface + state machine | `Hold/Notch/*` | Claude |
| Hold gesture, synthetic ⌘V, paste-queue tap | `Hold/Input/*` | Claude |
| Panel UI, tray, toast, drop strip | `Hold/UI/*` | Claude |
| Collect / paste in order | `Hold/Features/Collect/*` | Claude |
| File shelf | `Hold/Features/Shelf/*` | Claude |
| Grab (screen text + QR, overlay) | `Hold/Features/Grab/*` | Claude |
| Search sections | `Hold/Features/Search/SearchEngine.swift` | Claude |
| Clipboard engine | `Hold/Features/Clipboard/*` | Gemini, task 1 |
| Window switcher engine | `Hold/Features/Windows/*` | Gemini, task 2 |
| Fuzzy ranking + tests, permissions, onboarding, settings | `FuzzyMatch.swift`, `HoldTests/*`, `Hold/Permissions/*`, `Hold/Onboarding/*`, `Hold/Settings/*` | Gemini, task 3 |

Gemini's files start as working stubs with the final public API, so the app runs end to end before Gemini's versions land. The task prompts are in [`docs/gemini/`](docs/gemini). Rebuild them after a contract change with `python scripts/build_gemini_prompts.py`.

## Notes
- Not sandboxed: synthetic ⌘V and event taps don't work in the App Sandbox. It will ship as a direct download (Developer ID + notarization).
- The panel uses `NSWindow.sharingType = .none`, so screen shares and recordings never capture it.
- Clipboard items marked concealed or transient (what password managers set) are never stored, and copies from password managers are excluded by default.
- No networking. Nothing leaves your Mac.
