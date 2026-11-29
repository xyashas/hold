import AppKit

/// Collect mode: every copy also lands in an ordered tray under the notch, and each ⌘V
/// pastes the next item.
///
/// It starts two ways:
/// - **By hand** (⌘K, the panel button, the menu bar). When the tray runs out, the clipboard
///   you had before you started comes back.
/// - **Automatically**, when you copy two different things in a row without pasting in
///   between. Nothing is restored afterwards: the clipboard simply ends up holding the last
///   thing you copied, exactly as if Hold weren't there.
@MainActor final class CollectController: ObservableObject {
    @Published private(set) var isActive = false
    /// True when the current session was started by a copy burst rather than by hand.
    @Published private(set) var isAuto = false
    @Published private(set) var tray: [ClipItem] = []
    /// Index of the item the next ⌘V will paste.
    @Published private(set) var nextIndex = 0
    /// Set when the tap couldn't start because Accessibility isn't granted.
    @Published private(set) var needsAccessibility = false
    /// Bumped on every paste so views can play a little "sent" animation.
    @Published private(set) var pasteTick = 0

    /// Two copies closer together than this (with no paste in between) start auto-collect.
    static let burstWindow: TimeInterval = 15
    /// A second copy this soon after the first that overlaps it is a correction, not a new item.
    static let correctionWindow: TimeInterval = 4
    /// An auto session with no copy or paste for this long ends quietly.
    static let autoIdleTimeout: TimeInterval = 90

    unowned let app: AppState
    private let tap = PasteQueueTap()
    private var saved: [[NSPasteboard.PasteboardType: Data]] = []
    private var finishTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var pasteWatcher: Any?
    /// The most recent copy made while collect was off, for burst detection.
    private var lastLoose: (item: ClipItem, at: Date)?
    private var lastCaptureAt = Date.distantPast

    init(app: AppState) {
        self.app = app
        tap.onPaste = { [weak self] in
            MainActor.assumeIsolated { self?.pasteNext() }
        }
        installPasteWatcher()
    }

    /// A normal ⌘V between two copies means "copy, paste, copy, paste": not a burst.
    /// Global key monitors need Accessibility, so this is re-run when it's granted.
    func installPasteWatcher() {
        if let w = pasteWatcher { NSEvent.removeMonitor(w) }
        pasteWatcher = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard e.keyCode == KeySender.vKey,
                  e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else { return }
            MainActor.assumeIsolated { self?.lastLoose = nil }
        }
    }

    var remaining: Int { max(0, tray.count - nextIndex) }

    func toggle() { isActive ? stop() : start() }

    /// Starts collect mode by hand.
    func start() {
        guard !isActive else { return }
        saved = Self.snapshot(.general)
        tray = []
        nextIndex = 0
        needsAccessibility = false
        isAuto = false
        isActive = true
        lastLoose = nil
        Feel.engage()
        app.notch.collectChanged()
    }

    /// Ends collect mode. A manual session restores the clipboard you had before it started;
    /// an auto session leaves the last thing you copied on it.
    func stop() {
        guard isActive else { return }
        finishTask?.cancel()
        idleTask?.cancel()
        tap.stop()
        if isAuto {
            // Mid-way through the tray the clipboard holds whatever was pasted last;
            // put back the newest copy, which is what a plain ⌘V would have given you.
            if nextIndex > 0, nextIndex < tray.count, let last = tray.last {
                app.monitor.ignore(changeCount: app.clipboard.write(last))
            }
        } else {
            app.monitor.ignore(changeCount: Self.restore(saved, to: .general))
        }
        saved = []
        isActive = false
        isAuto = false
        tray = []
        nextIndex = 0
        lastLoose = nil
        app.notch.collectChanged()
    }

    func remove(_ id: UUID) {
        guard let i = tray.firstIndex(where: { $0.id == id }), i >= nextIndex else { return }
        tray.remove(at: i)
        if tray.isEmpty && isAuto { stop(); return }
        if remaining == 0 { tap.stop() }
        armIdle()
    }

    /// Moves a not-yet-pasted item to the front of the queue, so the next ⌘V pastes it.
    func pasteNextFirst(_ id: UUID) {
        guard let i = tray.firstIndex(where: { $0.id == id }), i > nextIndex else { return }
        let item = tray.remove(at: i)
        tray.insert(item, at: nextIndex)
        Feel.tick()
        armIdle()
    }

    /// Called by AppState for every new copy while collect is on.
    func captured(_ item: ClipItem) {
        guard isActive else { return }
        finishTask?.cancel()
        let now = Date()
        let gap = now.timeIntervalSince(lastCaptureAt)
        lastCaptureAt = now
        if let last = tray.last, tray.count - 1 >= nextIndex {
            // Copied the same thing twice "to be sure": keep one.
            if !item.contentHash.isEmpty, last.contentHash == item.contentHash, gap < 2 { return }
            // Re-copied with a slightly different selection: replace instead of adding.
            if gap < Self.correctionWindow, Self.isCorrection(last, item) {
                tray[tray.count - 1] = item
                armIdle()
                return
            }
        }
        tray.append(item)
        Feel.tick()
        if !tap.isRunning {
            needsAccessibility = !tap.start()
        }
        armIdle()
    }

    /// Called by AppState for every copy made while collect is off. Returns true when this
    /// copy started an auto session (the caller then skips its own "Copied" toast).
    @discardableResult
    func considerAuto(_ item: ClipItem) -> Bool {
        let now = Date()
        defer { lastLoose = (item, now) }
        guard !isActive, app.settings.autoCollect, Permissions.hasAccessibility,
              let prev = lastLoose else { return false }
        let gap = now.timeIntervalSince(prev.at)
        guard gap < Self.burstWindow else { return false }
        if !item.contentHash.isEmpty, prev.item.contentHash == item.contentHash { return false }
        if gap < Self.correctionWindow, Self.isCorrection(prev.item, item) { return false }

        saved = []
        tray = [prev.item, item]
        nextIndex = 0
        isAuto = true
        isActive = true
        lastCaptureAt = now
        needsAccessibility = !tap.start()
        Feel.engage()
        app.notch.collectChanged()
        armIdle()
        return true
    }

    private func pasteNext() {
        guard isActive, nextIndex < tray.count else { return }
        let cc = app.clipboard.write(tray[nextIndex])
        app.monitor.ignore(changeCount: cc)
        nextIndex += 1
        pasteTick += 1
        Feel.tick()
        armIdle()
        if nextIndex >= tray.count {
            // Let "All pasted" land, and give the target app time to read the pasteboard.
            finishTask = after(1.1) { [weak self] in self?.stop() }
        }
    }

    private func armIdle() {
        idleTask?.cancel()
        guard isAuto else { return }
        idleTask = after(Self.autoIdleTimeout) { [weak self] in self?.stop() }
    }

    /// Two copies that overlap heavily: the second one is a fix of the first.
    static func isCorrection(_ a: ClipItem, _ b: ClipItem) -> Bool {
        guard a.kind == .text || a.kind == .link, b.kind == .text || b.kind == .link,
              let ta = a.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              let tb = b.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !ta.isEmpty, !tb.isEmpty else { return false }
        if ta.contains(tb) || tb.contains(ta) { return true }
        let shorter = min(ta.count, tb.count)
        guard shorter >= 6 else { return false }
        let common = zip(ta, tb).prefix(while: { $0.0 == $0.1 }).count
        return Double(common) >= Double(shorter) * 0.6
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
