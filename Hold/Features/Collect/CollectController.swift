import AppKit

/// Collect mode: every copy also lands in an ordered tray under the notch, and each ⌘V
/// pastes the next item. When the tray runs out, your original clipboard comes back.
@MainActor final class CollectController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var tray: [ClipItem] = []
    /// Index of the item the next ⌘V will paste.
    @Published private(set) var nextIndex = 0
    /// Set when the tap couldn't start because Accessibility isn't granted.
    @Published private(set) var needsAccessibility = false

    unowned let app: AppState
    private let tap = PasteQueueTap()
    private var saved: [[NSPasteboard.PasteboardType: Data]] = []
    private var finishTask: Task<Void, Never>?

    init(app: AppState) {
        self.app = app
        tap.onPaste = { [weak self] in
            MainActor.assumeIsolated { self?.pasteNext() }
        }
    }

    var remaining: Int { max(0, tray.count - nextIndex) }

    func toggle() { isActive ? stop() : start() }

    func start() {
        guard !isActive else { return }
        saved = Self.snapshot(.general)
        tray = []
        nextIndex = 0
        needsAccessibility = false
        isActive = true
        app.notch.collectChanged()
    }

    /// Ends collect mode and restores the clipboard you had before it started.
    func stop() {
        guard isActive else { return }
        finishTask?.cancel()
        tap.stop()
        let cc = Self.restore(saved, to: .general)
        app.monitor.ignore(changeCount: cc)
        saved = []
        isActive = false
        tray = []
        nextIndex = 0
        app.notch.collectChanged()
    }

    func remove(_ id: UUID) {
        guard let i = tray.firstIndex(where: { $0.id == id }), i >= nextIndex else { return }
        tray.remove(at: i)
        if remaining == 0 { tap.stop() }
    }

    /// Called by AppState for every new copy.
    func captured(_ item: ClipItem) {
        guard isActive else { return }
        finishTask?.cancel()
        tray.append(item)
        if !tap.isRunning {
            needsAccessibility = !tap.start()
        }
    }

    private func pasteNext() {
        guard isActive, nextIndex < tray.count else { return }
        let cc = app.clipboard.write(tray[nextIndex])
        app.monitor.ignore(changeCount: cc)
        nextIndex += 1
        if nextIndex >= tray.count {
            // Give the target app time to read the pasteboard before restoring it.
            finishTask = after(0.6) { [weak self] in self?.stop() }
        }
    }

    // MARK: clipboard snapshot

    private static func snapshot(_ pb: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (pb.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            return d
        }
    }

    @discardableResult
    private static func restore(_ items: [[NSPasteboard.PasteboardType: Data]], to pb: NSPasteboard) -> Int {
        pb.clearContents()
        let objs: [NSPasteboardItem] = items.map { dict in
            let p = NSPasteboardItem()
            for (t, data) in dict { p.setData(data, forType: t) }
            p.setString("1", forType: .holdInternal)
            return p
        }
        if !objs.isEmpty { pb.writeObjects(objs) }
        return pb.changeCount
    }
}
