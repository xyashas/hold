import AppKit
import Foundation
import QuickLookThumbnailing

/// Live state of a file loaded into Hold's Fit screen.
enum FitState: Equatable {
    case empty
    /// File is loaded and waiting for the user to pick an app limit.
    case ready
    case working(phase: String)
    case done(outputURL: URL, finalBytes: Int64, note: String)
    case tooLarge(bestURL: URL?, bestBytes: Int64, message: String)
    case failed(String)
}

/// Orchestrates Fit inside the notch panel: loads a file without auto-running, lets the user
/// choose any app limit from the visual grid (or More apps / Custom MB), runs `FitEngine` off
/// the main thread with animated circular ring + byte progress, and exposes the output for
/// instant drag-out or copy.
@MainActor final class FitController: ObservableObject {
    @Published private(set) var sourceURL: URL?
    @Published private(set) var fileName: String = ""
    @Published private(set) var thumbnail: NSImage?
    @Published private(set) var originalBytes: Int64 = 0
    @Published private(set) var currentBytes: Int64 = 0
    @Published private(set) var progress: Double = 0
    /// Currently chosen app preset (nil until the user picks one for the loaded file).
    @Published private(set) var selectedPreset: FitPreset?
    /// Frontmost app hint (highlighted subtly in the grid, never auto-run without user click).
    @Published private(set) var suggestedPreset: FitPreset?
    @Published var showingMoreApps: Bool = false
    @Published private(set) var state: FitState = .empty

    unowned let app: AppState
    private var fitTask: Task<Void, Never>?

    init(app: AppState) {
        self.app = app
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

    /// Loads `url` into the Fit screen and waits for the user to choose an app limit.
    /// Does NOT auto-compress to a random app unless `preferredPreset` is explicitly provided.
    func start(with url: URL, preferredPreset: FitPreset? = nil) {
        load(url: url, preferredPreset: preferredPreset)
        Feel.engage()
        app.notch.openFit()
    }

    /// Loads a file into the Fit screen without forcing a mode change (e.g. dropped onto the Fit tab).
    func load(url: URL, preferredPreset: FitPreset? = nil) {
        fitTask?.cancel()
        fitTask = nil

        suggestedPreset = app.settings.fitAutoDetectApp ? detectFrontmostPreset() : nil
        selectedPreset = preferredPreset
        showingMoreApps = false

        sourceURL = url
        fileName = url.lastPathComponent
        originalBytes = FitEngine.fileSize(of: url)
        currentBytes = originalBytes
        progress = 0
        thumbnail = NSWorkspace.shared.icon(forFile: url.path)
        loadThumbnail(for: url)
        state = .ready

        if preferredPreset != nil {
            runFit()
        }
    }

    /// Picks a file using Finder's open sheet and loads it straight into Fit.
    /// When `preferredPreset` is provided (e.g. clicking Discord before picking a file),
    /// starts fitting for that exact app immediately after selection.
    func pickFile(preferredPreset: FitPreset? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = preferredPreset.map { "Choose a file to Fit for \($0.name)" } ?? "Choose a file to Fit"
        panel.prompt = preferredPreset == nil ? "Select" : "Fit"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            start(with: url, preferredPreset: preferredPreset)
        } else {
            app.notch.openFit()
        }
    }

    /// User clicked an app tile: starts fitting the loaded file to that app's exact limit.
    func selectPreset(_ preset: FitPreset) {
        Feel.tick()
        selectedPreset = preset
        if !preset.id.hasPrefix("custom-") {
            app.settings.fitLastPresetID = preset.id
        }
        if sourceURL != nil {
            runFit()
        }
    }

    /// Applies a custom megabyte target and starts fitting.
    func selectCustomLimit(mb: Double) {
        let preset = FitPreset.custom(mb: mb)
        Feel.tick()
        selectedPreset = preset
        if sourceURL != nil {
            runFit()
        }
    }

    func cancel() {
        fitTask?.cancel()
        fitTask = nil
        if sourceURL != nil {
            currentBytes = originalBytes
            progress = 0
            selectedPreset = nil
            state = .ready
        } else {
            state = .empty
        }
    }

    func clearFile() {
        fitTask?.cancel()
        fitTask = nil
        sourceURL = nil
        fileName = ""
        thumbnail = nil
        originalBytes = 0
        currentBytes = 0
        progress = 0
        selectedPreset = nil
        showingMoreApps = false
        state = .empty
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
        guard let url = sourceURL, let preset = selectedPreset else { return }
        fitTask?.cancel()

        let targetBytes = preset.limitBytes
        let limitLabel = preset.shortLimit
        let orig = FitEngine.fileSize(of: url)
        originalBytes = orig
        currentBytes = orig
        progress = 0.08
        state = .working(phase: "Fitting for \(preset.name)\u{2026}")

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
            size: CGSize(width: 240, height: 240),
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
