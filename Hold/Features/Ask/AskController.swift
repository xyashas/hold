import AppKit
import SwiftUI

/// Owns Ask Your Screen state: captures the active window/selection, streams answers
/// from Hold Cloud (zero setup) or local Ollama, and lets users Copy / Paste / Replace in 1 click.
@MainActor final class AskController: ObservableObject {
    @Published private(set) var context: AskContext?
    @Published private(set) var previewImage: NSImage?
    @Published var includeScreen: Bool = true
    @Published var includeSelection: Bool = true
    @Published var includeClipboard: Bool = false

    @Published private(set) var messages: [AskMessage] = []
    @Published var draft: String = ""
    @Published private(set) var isCapturing: Bool = false
    @Published private(set) var isStreaming: Bool = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var copiedMessageID: UUID?
    @Published private(set) var composerFocusToken: Int = 0

    unowned let app: AppState
    private var streamTask: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var lastPrompt: String?

    init(app: AppState) {
        self.app = app
    }

    var latestAssistantText: String? {
        messages.last(where: { $0.role == .assistant && !$0.text.isEmpty && $0.error == nil })?.text
    }

    var quickActions: [AskQuickAction] {
        AskPrompts.quickActions(
            bundleID: context?.bundleID,
            appName: context?.appName,
            windowTitle: context?.windowTitle,
            hasSelection: includeSelection && (context?.hasSelection ?? false),
            hasImage: includeScreen && (context?.hasImage ?? false)
        )
    }

    // MARK: - Entry points

    /// Triggered globally (`⌥⌘A`) or from the menu bar: captures the frontmost window + selection
    /// BEFORE opening the notch panel, then drops straight into the Ask tab.
    func startFromScreen(initialPrompt: String? = nil) {
        guard app.settings.askEnabled else { return }
        streamTask?.cancel()
        captureTask?.cancel()
        isStreaming = false
        errorMessage = nil

        let wasOpen = app.notch.mode == .open
        let preferredApp: NSRunningApplication? = {
            if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() {
                return front
            }
            return app.notch.lastExternalApp
        }()
        let excluded = app.settings.excludedBundleIDs
        let clipText = latestClipboardText()

        isCapturing = true
        Feel.tick()

        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if wasOpen {
                self.app.notch.dismiss(restoreFocus: true)
                try? await Task.sleep(nanoseconds: 170_000_000)
            }
            let captured = await AskCapture.captureActiveContext(
                preferredApp: preferredApp,
                excludedBundleIDs: excluded,
                clipboardText: clipText
            )
            guard !Task.isCancelled else { return }
            self.applyContext(captured, resetThread: true)
            self.isCapturing = false
            self.app.notch.openAsk()
            self.focusComposer()
            if let initialPrompt, !initialPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.send(initialPrompt)
            }
        }
    }

    /// Called when the user switches to the Ask tab inside an already-open panel.
    /// Automatically captures fresh context if none is loaded yet, or if the user switched
    /// windows/tabs since the last capture (and isn't mid-conversation).
    func ensureContextForTab() {
        focusComposer()
        guard !isCapturing, !isStreaming else { return }
        let preferredApp = app.notch.lastExternalApp
        let needsRefresh: Bool = {
            guard let existing = context else { return true }
            if !messages.isEmpty { return false }
            let appChanged = preferredApp?.bundleIdentifier != nil && preferredApp?.bundleIdentifier != existing.bundleID
            let stale = Date().timeIntervalSince(existing.capturedAt) > 2.5
            return appChanged || stale
        }()
        guard needsRefresh else { return }

        let excluded = app.settings.excludedBundleIDs
        let clipText = latestClipboardText()
        isCapturing = true
        captureTask?.cancel()
        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let captured = await AskCapture.captureActiveContext(
                preferredApp: preferredApp,
                excludedBundleIDs: excluded,
                clipboardText: clipText
            )
            guard !Task.isCancelled else { return }
            self.applyContext(captured, resetThread: false)
            self.isCapturing = false
        }
    }

    /// Re-captures the screen cleanly (briefly hides Hold so it never photographs itself).
    func recaptureScreen() {
        startFromScreen(initialPrompt: nil)
    }

    /// Pre-loads a specific Window card from Hold into Ask.
    func askAbout(window: WindowInfo) {
        guard app.settings.askEnabled else { return }
        streamTask?.cancel()
        captureTask?.cancel()
        isStreaming = false
        errorMessage = nil
        isCapturing = true
        let excluded = app.settings.excludedBundleIDs
        let clipText = latestClipboardText()

        app.notch.openAsk()
        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let captured = await AskCapture.captureSpecificWindow(
                window,
                excludedBundleIDs: excluded,
                clipboardText: clipText
            )
            guard !Task.isCancelled else { return }
            self.applyContext(captured, resetThread: true)
            self.isCapturing = false
            self.focusComposer()
        }
    }

    /// Pre-loads a Clipboard item (text, link, image, or file) into Ask.
    func askAbout(clip: ClipItem) {
        guard app.settings.askEnabled else { return }
        streamTask?.cancel()
        captureTask?.cancel()
        isStreaming = false
        errorMessage = nil

        app.notch.openAsk()
        switch clip.kind {
        case .text, .link:
            let ctx = AskContext(
                appName: clip.sourceAppName ?? "Clipboard",
                bundleID: clip.sourceBundleID,
                windowTitle: clip.title,
                selectedText: clip.text,
                clipboardText: nil,
                imageJPEGData: nil,
                imageSize: nil,
                isExcludedApp: false,
                sourceLabel: clip.kind == .link ? "Clipboard link" : "Clipboard text"
            )
            applyContext(ctx, resetThread: true)
            focusComposer()
        case .image:
            if let url = app.clipboard.imageURL(for: clip) {
                isCapturing = true
                captureTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    let ctx = await AskCapture.captureImageFile(
                        url: url,
                        title: clip.sourceAppName.map { "Image from \($0)" } ?? "Clipboard image",
                        appName: clip.sourceAppName,
                        bundleID: clip.sourceBundleID,
                        clipboardText: self.latestClipboardText()
                    )
                    guard !Task.isCancelled else { return }
                    self.applyContext(ctx, resetThread: true)
                    self.isCapturing = false
                    self.focusComposer()
                }
            }
        case .file:
            if let url = app.clipboard.fileURLs(for: clip).first {
                askAbout(fileURL: url, name: clip.fileNames.first ?? url.lastPathComponent)
            }
        }
    }

    /// Pre-loads a Shelf file (image or text file) into Ask.
    func askAbout(file: ShelfFile) {
        guard let url = app.shelf.url(for: file) else { return }
        askAbout(fileURL: url, name: file.name)
    }

    func askAbout(fileURL: URL, name: String) {
        guard app.settings.askEnabled else { return }
        streamTask?.cancel()
        captureTask?.cancel()
        isStreaming = false
        errorMessage = nil
        app.notch.openAsk()

        let ext = fileURL.pathExtension.lowercased()
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff", "bmp"]
        if imageExts.contains(ext) {
            isCapturing = true
            captureTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let ctx = await AskCapture.captureImageFile(
                    url: fileURL,
                    title: name,
                    clipboardText: self.latestClipboardText()
                )
                guard !Task.isCancelled else { return }
                self.applyContext(ctx, resetThread: true)
                self.isCapturing = false
                self.focusComposer()
            }
        } else if let text = try? String(contentsOf: fileURL, encoding: .utf8), !text.isEmpty {
            let ctx = AskContext(
                appName: "Files",
                bundleID: nil,
                windowTitle: name,
                selectedText: String(text.prefix(12_000)),
                clipboardText: nil,
                imageJPEGData: nil,
                imageSize: nil,
                isExcludedApp: false,
                sourceLabel: "Shelf file"
            )
            applyContext(ctx, resetThread: true)
            focusComposer()
        } else {
            let ctx = AskContext(
                appName: "Files",
                bundleID: nil,
                windowTitle: name,
                selectedText: "File path: \(fileURL.path)",
                clipboardText: nil,
                imageJPEGData: nil,
                imageSize: nil,
                isExcludedApp: false,
                sourceLabel: "Shelf file"
            )
            applyContext(ctx, resetThread: true)
            focusComposer()
        }
    }

    // MARK: - Sending & streaming

    func sendDraft() {
        let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        draft = ""
        send(q)
    }

    func send(_ prompt: String) {
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        streamTask?.cancel()
        errorMessage = nil
        lastPrompt = clean
        Feel.tick()

        let historyTurns: [AskService.Turn] = messages
            .filter { !$0.isStreaming && $0.error == nil && !$0.text.isEmpty }
            .map { AskService.Turn(role: $0.role, text: $0.text) }

        let userMsg = AskMessage(role: .user, text: clean)
        let assistantID = UUID()
        let assistantMsg = AskMessage(id: assistantID, role: .assistant, text: "", isStreaming: true)
        messages.append(userMsg)
        messages.append(assistantMsg)
        isStreaming = true

        let payloadContext: AskPayloadContext = (context ?? AskContext()).sanitized(
            includeImage: includeScreen,
            includeSelection: includeSelection,
            includeClipboard: includeClipboard
        )

        let config = AskService.Configuration(
            mode: app.settings.askBackendMode,
            cloudEndpoint: app.settings.askEndpointURL,
            ollamaURL: app.settings.askOllamaURL,
            ollamaModel: app.settings.askOllamaModel
        )

        streamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await AskService.stream(
                    prompt: clean,
                    history: historyTurns,
                    context: payloadContext,
                    config: config
                ) { [weak self] delta in
                    await MainActor.run {
                        guard let self,
                              let idx = self.messages.firstIndex(where: { $0.id == assistantID }) else { return }
                        self.messages[idx].text += delta
                    }
                }

                if let idx = self.messages.firstIndex(where: { $0.id == assistantID }) {
                    self.messages[idx].isStreaming = false
                }
                self.isStreaming = false
                Feel.soft()
            } catch is CancellationError {
                if let idx = self.messages.firstIndex(where: { $0.id == assistantID }) {
                    self.messages[idx].isStreaming = false
                    if self.messages[idx].text.isEmpty {
                        self.messages.remove(at: idx)
                    }
                }
                self.isStreaming = false
            } catch {
                let msg = error.localizedDescription
                if let idx = self.messages.firstIndex(where: { $0.id == assistantID }) {
                    self.messages[idx].isStreaming = false
                    if self.messages[idx].text.isEmpty {
                        self.messages[idx].error = msg
                    }
                }
                self.errorMessage = msg
                self.isStreaming = false
            }
        }
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        for i in messages.indices where messages[i].isStreaming {
            messages[i].isStreaming = false
        }
    }

    func retryLast() {
        guard let lastPrompt else { return }
        // Remove the trailing failed assistant/user pair so the thread stays tidy.
        if let last = messages.last, last.role == .assistant {
            messages.removeLast()
        }
        if let last = messages.last, last.role == .user, last.text == lastPrompt {
            messages.removeLast()
        }
        send(lastPrompt)
    }

    func newThread() {
        stopStreaming()
        messages.removeAll()
        errorMessage = nil
        lastPrompt = nil
        Feel.soft()
        focusComposer()
    }

    func focusComposer() {
        composerFocusToken += 1
    }

    // MARK: - Output actions (Copy / Paste / Replace)

    func copyText(_ text: String, messageID: UUID? = nil) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(clean, forType: .string)
        app.monitor.ignore(changeCount: pb.changeCount)
        Feel.tick()
        if let messageID {
            withAnimation(Theme.Motion.pop) { copiedMessageID = messageID }
            after(1.3) { [weak self] in
                guard let self, self.copiedMessageID == messageID else { return }
                withAnimation(.easeOut(duration: 0.2)) { self.copiedMessageID = nil }
            }
        }
    }

    /// Writes the answer to the clipboard, folds the notch back to the previous app, and hits ⌘V.
    /// If text was highlighted in the previous app, this replaces the selection seamlessly.
    func pasteIntoPreviousApp(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(clean, forType: .string)
        app.monitor.ignore(changeCount: pb.changeCount)
        Feel.engage()
        app.notch.dismiss(restoreFocus: true)
        guard Permissions.hasAccessibility else {
            after(0.18) { [weak self] in
                self?.app.notch.showNotice(
                    title: "Answer copied",
                    detail: "Press ⌘V to paste — or allow Accessibility for 1-click paste",
                    symbol: "doc.on.clipboard.fill",
                    style: .success
                )
            }
            return
        }
        after(0.14) { KeySender.commandV() }
    }

    // MARK: - Helpers

    private func applyContext(_ ctx: AskContext, resetThread: Bool) {
        context = ctx
        if let data = ctx.imageJPEGData {
            previewImage = NSImage(data: data)
        } else {
            previewImage = nil
        }
        includeScreen = ctx.hasImage && !ctx.isExcludedApp
        includeSelection = ctx.hasSelection
        includeClipboard = false
        if resetThread {
            messages.removeAll()
            errorMessage = nil
            lastPrompt = nil
        }
    }

    private func latestClipboardText() -> String? {
        for item in app.clipboard.items.prefix(5) {
            if (item.kind == .text || item.kind == .link), let t = item.text, !t.isEmpty {
                return t
            }
        }
        return nil
    }
}
