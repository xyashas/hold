import AppKit
import Combine

/// Owns every service. Created once by the app delegate.
@MainActor final class AppState {
    let settings: AppSettings
    let clipboard: ClipboardStore
    let monitor: ClipboardMonitor
    let windows: WindowService
    let shelf: ShelfStore
    let gestureEvents: GestureEvents
    private(set) var collect: CollectController!
    private(set) var notch: NotchController!

    /// Set by the app delegate.
    var openSettings: () -> Void = {}

    private var bag = Set<AnyCancellable>()

    init() {
        settings = AppSettings.shared
        clipboard = ClipboardStore()
        monitor = ClipboardMonitor(store: clipboard)
        windows = WindowService()
        shelf = ShelfStore()
        gestureEvents = GestureEvents()
        collect = CollectController(app: self)
        notch = NotchController(app: self)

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
        Task { await windows.refresh() }
    }

    private func didCapture(_ item: ClipItem) {
        if collect.isActive {
            collect.captured(item)
        } else if settings.copyToasts {
            notch.showCopied(item)
        }
    }
}
