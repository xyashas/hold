import AppKit
import Foundation
import QuickLookThumbnailing

/// Live state of an active Fit session in the notch.
enum FitState: Equatable {
    case idle
    case working(phase: String)
    case done(outputURL: URL, finalBytes: Int64, note: String)
    case tooLarge(bestURL: URL?, bestBytes: Int64, message: String)
    case failed(String)
}

/// Orchestrates Fit inside the notch: auto-detects the active app's upload limit,
/// runs `FitEngine` off the main thread with live animated byte progress, and exposes
/// the result for instant drag-out, copy, or Shelf storage.
@MainActor final class FitController: ObservableObject {
    @Published private(set) var sourceURL: URL?
    @Published private(set) var fileName: String = ""
    @Published private(set) var thumbnail: NSImage?
    @Published private(set) var originalBytes: Int64 = 0
    @Published private(set) var currentBytes: Int64 = 0
    @Published private(set) var progress: Double = 0
    @Published private(set) var selectedPreset: FitPreset
    /// Auto-detected preset matching the frontmost app / browser tab before Fit opened.
    @Published private(set) var detectedPreset: FitPreset?
    @Published private(set) var state: FitState = .idle

    unowned let app: AppState
    private var fitTask: Task<Void, Never>?

    init(app: AppState) {
        self.app = app
        self.selectedPreset = FitPreset.byID(app.settings.fitLastPresetID) ?? FitPreset.defaultPreset
    }

    /// Best target limit to advertise on the notch drop zone right now.
    var activeDropPreset: FitPreset {
        if app.settings.fitAutoDetectApp, let auto = detectFrontmostPreset() {
            return auto
        }
        return FitPreset.byID(app.settings.fitLastPresetID) ?? selectedPreset
    }

    /// Quick-chip presets displayed on the Fit card (kept tight & uncluttered; all 27 apps live in the popover).
    var quickPresets: [FitPreset] {
        var list: [FitPreset] = []
        var seen = Set<String>()
        func add(_ p: FitPreset) {
            if seen.insert(p.id).inserted { list.append(p) }
        }
        if let det = detectedPreset { add(det) }
        if !selectedPreset.id.hasPrefix("custom-") { add(selectedPreset) }
        for p in FitPreset.all where p.isQuickDefault {
            if list.count >= 5 { break }
            add(p)
        }
        return Array(list.prefix(5))
    }

    /// URL currently ready to drag out or copy (fitted output, or best-effort copy).
    var outputURL: URL? {
        switch state {
        case .done(let url, _, _): return url
        case .tooLarge(let url, _, _): return url
        default: return nil
        }
    }

    var isWorking: Bool {
        if case .working = state { return true }
        return false
    }

    /// Opens the Fit card in the notch for `url` and immediately starts shrinking to the active preset.
    func start(with url: URL, preferredPreset: FitPreset? = nil) {
        fitTask?.cancel()

        let detected = app.settings.fitAutoDetectApp ? detectFrontmostPreset() : nil
        detectedPreset = detected

        if let preferredPreset {
            selectedPreset = preferredPreset
        } else if let detected {
            selectedPreset = detected
        } else {
            selectedPreset = FitPreset.byID(app.settings.fitLastPresetID) ?? FitPreset.defaultPreset
        }

        sourceURL = url
        fileName = url.lastPathComponent
        originalBytes = FitEngine.fileSize(of: url)
        currentBytes = originalBytes
        progress = 0
        thumbnail = NSWorkspace.shared.icon(forFile: url.path)
        loadThumbnail(for: url)

        Feel.engage()
        app.notch.showFit()
        runFit()
    }

    /// Switches to a specific app preset and immediately re-fits from the untouched original file.
    func selectPreset(_ preset: FitPreset) {
        Feel.tick()
        selectedPreset = preset
        if !preset.id.hasPrefix("custom-") {
            app.settings.fitLastPresetID = preset.id
        }
        runFit()
    }

    /// Applies a custom megabyte target and immediately re-fits from the original file.
    func selectCustomLimit(mb: Double) {
        let preset = FitPreset.custom(mb: mb)
        Feel.tick()
        selectedPreset = preset
        runFit()
    }

    func cancel() {
        fitTask?.cancel()
        fitTask = nil
        if isWorking {
            state = .failed("Cancelled")
            progress = 0
        }
    }

    func dismiss() {
        fitTask?.cancel()
        fitTask = nil
        state = .idle
        app.notch.dismissFit()
    }

    func copyOutputToClipboard() {
        guard let url = outputURL else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        app.monitor.ignore(changeCount: pb.changeCount)
        Feel.tick()
    }

    func revealOutputInFinder() {
        guard let url = outputURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Running FitEngine

    private func runFit() {
        guard let url = sourceURL else { return }
        fitTask?.cancel()

        let targetBytes = selectedPreset.limitBytes
        let limitLabel = selectedPreset.shortLimit
        let orig = FitEngine.fileSize(of: url)
        originalBytes = orig
        currentBytes = orig
        progress = 0.04
        state = .working(phase: "Starting\u{2026}")

        fitTask = Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await Task.detached(priority: .userInitiated) {
                    try await FitEngine.fit(
                        url: url,
                        targetBytes: targetBytes,
                        limitLabel: limitLabel,
                        onProgress: { prog in
                            Task { @MainActor [weak self] in
                                guard let self, !Task.isCancelled else { return }
                                self.currentBytes = prog.currentBytes
                                self.progress = prog.fraction
                                if case .working = self.state {
                                    self.state = .working(phase: prog.phase)
                                }
                            }
                        }
                    )
                }.value

                guard !Task.isCancelled else { return }
                switch outcome {
                case .alreadyFits(let origURL, let bytes):
                    self.currentBytes = bytes
                    self.progress = 1.0
                    self.state = .done(outputURL: origURL, finalBytes: bytes, note: "Already fits")
                    self.app.shelf.add([origURL])
                    Feel.engage()

                case .fitted(let outURL, _, let finalBytes, let note):
                    self.currentBytes = finalBytes
                    self.progress = 1.0
                    self.state = .done(outputURL: outURL, finalBytes: finalBytes, note: note)
                    self.app.shelf.add([outURL])
                    Feel.engage()

                case .tooLarge(let bestURL, _, let bestBytes, _, let message):
                    self.currentBytes = bestBytes
                    self.progress = 1.0
                    self.state = .tooLarge(bestURL: bestURL, bestBytes: bestBytes, message: message)
                    if let bestURL { self.app.shelf.add([bestURL]) }
                    Feel.tick()
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.state = .failed(error.localizedDescription)
                self.progress = 0
            }
        }
    }

    private func detectFrontmostPreset() -> FitPreset? {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication
        let bundleID = (front?.processIdentifier != myPID) ? front?.bundleIdentifier : nil
        let frontWindowTitle: String? = {
            if let pid = front?.processIdentifier, pid != myPID,
               let match = app.windows.windows.first(where: { $0.pid == pid }) {
                return match.title
            }
            return app.windows.windows.first?.title
        }()
        return FitMath.presetForFrontmostApp(bundleID: bundleID, windowTitle: frontWindowTitle)
    }

    private func loadThumbnail(for url: URL) {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 128, height: 128),
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let cg = rep?.cgImage else { return }
            let size = CGSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard self?.sourceURL == url else { return }
                    self?.thumbnail = NSImage(cgImage: cg, size: size)
                }
            }
        }
    }
}
