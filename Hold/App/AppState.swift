import AppKit
import Combine

/// Owns every service. Created once by the app delegate.
@MainActor final class AppState {
    let settings: AppSettings
    let clipboard: ClipboardStore
    let monitor: ClipboardMonitor
    let windows: WindowService
    let shelf: ShelfStore
    let sessions: SessionStore
    let gestureEvents: GestureEvents
    private(set) var collect: CollectController!
    private(set) var notch: NotchController!
    private(set) var grab: GrabController!
    private(set) var fit: FitController!
    private(set) var ask: AskController!

    /// Set by the app delegate.
    var openSettings: () -> Void = {}

    private var bag = Set<AnyCancellable>()

    init() {
        settings = AppSettings.shared
        clipboard = ClipboardStore()
        monitor = ClipboardMonitor(store: clipboard)
        windows = WindowService()
        shelf = ShelfStore()
        sessions = SessionStore()
        gestureEvents = GestureEvents()
        collect = CollectController(app: self)
        notch = NotchController(app: self)
        grab = GrabController(app: self)
        fit = FitController(app: self)
        ask = AskController(app: self)

        clipboard.limit = settings.historyLimit
        settings.$historyLimit.sink { [weak self] v in self?.clipboard.limit = v }.store(in: &bag)

        monitor.isExcluded = { [weak self] id in
            guard let id, let self else { return false }
            return self.settings.excludedBundleIDs.contains(id)
        }
        monitor.onCapture = { [weak self] item in self?.didCapture(item) }
    }

    func start() {
        monitor.start()
        notch.install()
        FitEngine.pruneOldCache()
        Task { await windows.refresh() }
    }

    private func didCapture(_ item: ClipItem) {
        if collect.isActive {
            collect.captured(item)
        } else if collect.considerAuto(item) {
            // The tray took over the notch; no "Copied" toast.
        } else if settings.copyToasts {
            notch.showCopied(item)
        }
    }

    /// Text that Grab read off the screen. It's already in the history and on the clipboard;
    /// this routes it like a copy so it can join (or start) a collect session.
    func didGrab(_ item: ClipItem, lines: Int) {
        if collect.isActive {
            collect.captured(item)
        } else if collect.considerAuto(item) {
            // Tray shown.
        } else {
            notch.showGrabbed(item, lines: lines)
        }
    }
}
