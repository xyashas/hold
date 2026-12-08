import AppKit
import Combine
import SwiftUI

enum PeekKind: Equatable { case toast, tray, shelfDrop }
enum NotchMode: Equatable { case collapsed, peek(PeekKind), open }

enum ToastStyle: Equatable { case success, warning }

struct ToastInfo: Equatable {
    var id = UUID()
    var title: String
    var detail: String
    var bundleID: String?
    var symbol: String
    var image: NSImage?
    /// Live colour swatch when the user copied a hex code (e.g. #7c6cff).
    var swatch: NSColor? = nil
    /// Tiny micro-badge over the source app icon (e.g. "link", "photo", "doc.on.doc").
    var kindSymbol: String? = nil
    var style: ToastStyle = .success
    /// Small trailing label, e.g. "4 lines" or "HEX".
    var badge: String?
    /// How long it stays up; drives the thin countdown line under it.
    var duration: Double = 1.5
    /// Smart actions offered right in the toast (e.g. Directions for an address).
    var actions: [SmartAction] = []
    /// Whether clicking the toast body opens Hold so you can act on it immediately.
    var opensPanelOnTap: Bool = false
}

/// Things you can do to a result from the keyboard or its right-click menu.
enum CellAction { case activate, copy, pin, remove, reveal, rename, close, quit, fit, ask }

/// Owns the notch surface: which state it's in, the animated shape values, the panel's
/// search/selection state, and the keyboard and mouse handling around it.
@MainActor final class NotchController: ObservableObject {
    // MARK: animated surface
    @Published private(set) var mode: NotchMode = .collapsed
    /// The state whose content is currently rendered (lags `mode` while content cross-fades).
    @Published private(set) var shown: NotchMode = .collapsed
    @Published private(set) var bodyWidth: CGFloat = 200
    @Published private(set) var bodyHeight: CGFloat = 32
    @Published private(set) var bottomRadius: CGFloat = 9
    @Published private(set) var ear: CGFloat = 0
    @Published private(set) var openness: CGFloat = 0
    @Published private(set) var contentVisible = false
    @Published private(set) var geometry: NotchGeometry

    // MARK: panel content
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            selection = 0
            previewing = false
            withAnimation(.easeOut(duration: 0.18)) { rebuild() }
        }
    }
    @Published var tab: PanelTab = .windows {
        didSet {
            guard tab != oldValue else { return }
            let order = PanelTab.allCases
            tabForward = (order.firstIndex(of: tab) ?? 0) > (order.firstIndex(of: oldValue) ?? 0)
            selection = 0
            previewing = false
            rebuild()
        }
    }
    @Published var clipFilter: ClipFilter = .all {
        didSet {
            guard clipFilter != oldValue else { return }
            selection = 0
            withAnimation(Theme.Motion.select) { rebuild() }
        }
    }
    /// Which way the results slide when the tab changes.
    @Published private(set) var tabForward = true
    /// The result that was just activated: it dips and glows for a beat before the action runs.
    @Published private(set) var firingID: String?
    /// The result that was just copied with ⌘C: shows a "Copied" tag before the panel closes.
    @Published private(set) var copiedID: String?
    /// The footer keycap matching the key you just pressed lights up.
    @Published private(set) var litKey: String?
    private var litTask: Task<Void, Never>?
    @Published private(set) var sections: [ResultSection] = []
    @Published var selection = 0
    @Published private(set) var focusToken = 0
    @Published private(set) var toast: ToastInfo?
    @Published private(set) var isToastHovered = false
    @Published private(set) var dropMessage: String?
    @Published private(set) var dragHoverFit = false
    @Published private(set) var hint: String?
    /// Space toggles a large preview of the selected item.
    @Published var previewing = false

    private(set) var flat: [HoldResult] = []
    var selectedID: String? { flat.indices.contains(selection) ? flat[selection].id : nil }
    var selectedResult: HoldResult? { flat.indices.contains(selection) ? flat[selection] : nil }

    var visibleTabs: [PanelTab] {
        PanelTab.allCases.filter { t in
            if t == .fit && !app.settings.fitEnabled { return false }
            if t == .ask && !app.settings.askEnabled { return false }
            return true
        }
    }

    /// Calm, minimal footer hints for whatever is currently focused.
    var footerHints: [(String, String)] {
        if tab == .fit && query.isEmpty {
            if app.fit.outputURL != nil {
                return [("⌘C", "Copy file")]
            }
            return []
        }
        if tab == .ask && query.isEmpty {
            if app.ask.latestAssistantText != nil {
                return [("⌘↩", "Paste"), ("⌘C", "Copy")]
            }
            return []
        }
        var h: [(String, String)] = []
        switch selectedResult {
        case .window?: h.append(("↩", "Switch"))
        case .clip?: h.append(("↩", "Paste"))
        case .file?: h.append(("↩", "Open"))
        case .session?: h.append(("↩", "Restore"))
        case nil: break
        }
        if selectedResult != nil {
            h.append(("space", previewing ? "Close" : "Preview"))
        }
        return h
    }

    /// When the keyboard last moved the selection. Hover waits a beat after that, so rows
    /// scrolling under a resting pointer don't steal the selection back.
    private var lastKeyMove = Date.distantPast

    unowned let app: AppState
    private let panel: NotchPanel
    private let hotZone: NotchHotZone
    private var pending: [Task<Void, Never>] = []
    private var toastTask: Task<Void, Never>?
    private var hoverTask: Task<Void, Never>?
    private var dragExitTask: Task<Void, Never>?
    private var monitors: [Any] = []
    private var bag = Set<AnyCancellable>()
    private var holdActive = false
    private var movedDuringHold = false
    private var previousApp: NSRunningApplication?
    var lastExternalApp: NSRunningApplication? { previousApp }
    private var primed = false
    /// In-flight lock preventing overlapping save/restore session animations from competing.
    private var isSessionTransitionInFlight = false

    init(app: AppState) {
        self.app = app
        geometry = NotchGeometry.primary()
        panel = NotchPanel()
        hotZone = NotchHotZone()
    }

    // MARK: setup

    func install() {
        let root = NotchRootView(c: self)
            .environmentObject(app.clipboard)
            .environmentObject(app.windows)
            .environmentObject(app.shelf)
            .environmentObject(app.collect)
            .environmentObject(app.fit)
            .environmentObject(app.ask)
            .environmentObject(app.settings)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
        panel.sharingType = app.settings.hideFromScreenCapture ? .none : .readOnly
        app.settings.$hideFromScreenCapture
            .receive(on: RunLoop.main)
            .sink { [weak self] hide in
                self?.panel.sharingType = hide ? .none : .readOnly
            }
            .store(in: &bag)

        resetToNotch()
        placeHotZone()

        let z = hotZone.zone
        z.onClick = { [weak self] in self?.notchClicked() }
        z.onHover = { [weak self] inside in self?.notchHovered(inside) }
        z.onDragEnter = { [weak self] in self?.dragEntered() }
        z.onDragMove = { [weak self] overFit in self?.dragMoved(overFit: overFit) }
        z.onDragExit = { [weak self] in self?.dragExited() }
        z.onDrop = { [weak self] urls, overFit in self?.dropped(urls, fit: overFit) ?? false }
        hotZone.orderFrontRegardless()

        // Keyboard while the panel is open.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            let swallow = MainActor.assumeIsolated { self?.handleKey(e) ?? false }
            return swallow ? nil : e
        }) { monitors.append(m) }
        // Clicking anywhere else closes the panel.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { if self?.mode == .open { self?.dismiss() } }
        }) { monitors.append(m) }

        let nc = NotificationCenter.default
        nc.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.screensChanged() }.store(in: &bag)
        let wnc = NSWorkspace.shared.notificationCenter
        wnc.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in if self?.mode == .open { self?.dismiss() } }.store(in: &bag)
        wnc.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] n in
                guard let self, self.mode == .open,
                      let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      a.processIdentifier != getpid() else { return }
                self.dismiss(restoreFocus: false)
            }.store(in: &bag)

        // Keep search results fresh while open (only stores that feed SearchEngine).
        for pub in [app.clipboard.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                    app.windows.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                    app.shelf.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                    app.sessions.objectWillChange.map { _ in () }.eraseToAnyPublisher()] {
            pub.receive(on: RunLoop.main).sink { [weak self] in
                guard let self, self.mode == .open else { return }
                self.objectWillChange.send()
                self.rebuild()
            }.store(in: &bag)
        }

        // Refresh footer hints when Fit output readiness or Ask answer availability changes,
        // WITHOUT running SearchEngine.sections on every encoding tick or streaming token.
        app.fit.$state
            .map { state -> Bool in
                switch state {
                case .done: return true
                case .tooLarge(let url, _, _): return url != nil
                default: return false
                }
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.mode == .open, self.tab == .fit else { return }
                self.objectWillChange.send()
            }
            .store(in: &bag)

        app.ask.$messages
            .map { msgs in msgs.contains { $0.role == .assistant && !$0.text.isEmpty && $0.error == nil } }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.mode == .open, self.tab == .ask else { return }
                self.objectWillChange.send()
            }
            .store(in: &bag)
    }

    // MARK: public actions

    func open() {
        guard mode != .open else { return }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() {
            previousApp = front
        }
        query = ""
        tab = .windows
        clipFilter = .all
        selection = 0
        previewing = false
        firingID = nil
        copiedID = nil
        rebuild()
        sound("Pop")
        Feel.tick()
        Task { await app.windows.refresh() }
        go(.open)
    }

    /// Closes the panel. If collect mode is on, it folds back into the tray strip.
    func dismiss(restoreFocus: Bool = true) {
        guard mode != .collapsed else { return }
        holdActive = false
        previewing = false
        let target: NotchMode = app.collect.isActive ? .peek(.tray) : .collapsed
        if mode == .open { handBackFocus(activatePrevious: restoreFocus) }
        go(target)
    }

    func toggle() { mode == .open ? dismiss() : open() }

    func holdBegan() {
        if mode != .open { open() }
        holdActive = true
        movedDuringHold = false
    }

    func holdEnded() {
        guard holdActive else { return }
        holdActive = false
        if mode == .open && movedDuringHold { activateSelection() }
    }

    func collectChanged() {
        if app.collect.isActive {
            if mode == .open { handBackFocus(activatePrevious: true) }
            go(.peek(.tray))
        } else if mode == .peek(.tray) {
            go(.collapsed)
        }
    }

    /// Opens the notch panel directly onto the Fit screen (preserving the loaded file).
    func openFit() {
        toastTask?.cancel()
        dragExitTask?.cancel()
        placeHotZone()
        if mode != .open {
            if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() {
                previousApp = front
            }
            query = ""
            tab = .fit
            selection = 0
            previewing = false
            firingID = nil
            copiedID = nil
            rebuild()
            sound("Pop")
            Feel.tick()
            Task { await app.windows.refresh() }
            go(.open)
        } else {
            query = ""
            previewing = false
            withAnimation(Theme.Motion.select) { tab = .fit }
        }
    }

    /// Opens the notch panel directly onto the Ask Your Screen tab (preserving the captured context).
    func openAsk() {
        toastTask?.cancel()
        dragExitTask?.cancel()
        placeHotZone()
        if mode != .open {
            if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() {
                previousApp = front
            }
            query = ""
            tab = .ask
            selection = 0
            previewing = false
            firingID = nil
            copiedID = nil
            rebuild()
            sound("Pop")
            Feel.tick()
            Task { await app.windows.refresh() }
            go(.open)
        } else {
            query = ""
            previewing = false
            withAnimation(Theme.Motion.select) { tab = .ask }
        }
        after(0.18) { [weak self] in self?.app.ask.focusComposer() }
    }

    func showCopied(_ item: ClipItem) {
        let swatch = SmartActions.swatch(for: item)
        let acts = Array(SmartActions.actions(for: item, app: app).prefix(2))
        let detail: String
        let kindSymbol: String
        var badge: String?

        switch item.kind {
        case .image:
            detail = item.sourceAppName.map { "Image from \($0)" } ?? "Image saved to clipboard"
            kindSymbol = "photo.fill"
            badge = "IMG"
        case .link:
            if let u = URL(string: item.text ?? ""), let host = u.host {
                let cleanHost = host.replacingOccurrences(of: "www.", with: "")
                let path = u.path.count > 1 ? u.path : ""
                detail = cleanHost + path
            } else {
                detail = item.title
            }
            kindSymbol = "link"
            badge = acts.isEmpty ? "LINK" : nil
        case .file:
            detail = item.title
            kindSymbol = "doc.fill"
            badge = item.fileNames.count > 1 ? "\(item.fileNames.count) files" : "FILE"
        case .text:
            detail = item.title
            kindSymbol = swatch != nil ? "paintpalette.fill" : "text.alignleft"
            if swatch != nil {
                badge = "HEX"
            } else if acts.isEmpty {
                let raw = (item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let lines = raw.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
                let words = raw.split(whereSeparator: \.isWhitespace).count
                if lines > 1 {
                    badge = "\(lines) lines"
                } else if words >= 4 {
                    badge = "\(words) words"
                }
            }
        }

        Feel.tick()
        showToast(
            ToastInfo(
                title: swatch != nil ? "Color copied" : "Copied",
                detail: detail,
                bundleID: item.sourceBundleID,
                symbol: kindSymbol,
                image: item.kind == .image ? app.clipboard.image(for: item) : nil,
                swatch: swatch,
                kindSymbol: kindSymbol,
                badge: badge,
                actions: acts,
                opensPanelOnTap: true
            ),
            duration: acts.isEmpty ? 1.65 : 3.8
        )
    }

    /// Grab finished: what it read, and how much.
    func showGrabbed(_ item: ClipItem, lines: Int) {
        let link = item.kind == .link
        let swatch = SmartActions.swatch(for: item)
        // Grabbed an address off a poster? Directions is right there, same as a normal copy.
        let acts = Array(SmartActions.actions(for: item, app: app).prefix(2))
        Feel.tick()
        showToast(
            ToastInfo(
                title: link ? "Link grabbed" : (swatch != nil ? "Color grabbed" : "Text grabbed"),
                detail: item.title,
                symbol: link ? "qrcode.viewfinder" : "text.viewfinder",
                swatch: swatch,
                kindSymbol: link ? "qrcode" : "text.viewfinder",
                badge: link || !acts.isEmpty ? nil : (swatch != nil ? "HEX" : (lines == 1 ? "1 line" : "\(lines) lines")),
                actions: acts,
                opensPanelOnTap: true
            ),
            duration: acts.isEmpty ? 2.0 : 4.0
        )
    }

    /// A short message from the notch (a missing permission, nothing found…).
    func showNotice(title: String, detail: String, symbol: String, style: ToastStyle) {
        showToast(ToastInfo(title: title, detail: detail, symbol: symbol, style: style), duration: 2.5)
    }

    private func showToast(_ info: ToastInfo, duration: Double = 1.5) {
        guard mode == .collapsed || mode == .peek(.toast) else { return }
        var info = info
        info.duration = duration
        isToastHovered = false
        toast = info
        go(.peek(.toast))
        toastTask?.cancel()
        toastTask = after(duration) { [weak self] in
            guard let self, self.mode == .peek(.toast) else { return }
            self.isToastHovered = false
            self.go(.collapsed)
        }
    }

    func toastTapped() {
        guard mode == .peek(.toast), toast?.opensPanelOnTap == true else { return }
        toastTask?.cancel()
        isToastHovered = false
        open()
    }

    /// Opens Finder picker to add files directly onto the Shelf from the Files tab.
    func pickFilesForShelf() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Add files to Hold Shelf"
        panel.prompt = "Hold"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            app.shelf.add(panel.urls)
            Feel.engage()
            if mode != .open { open() }
            tab = .files
        }
    }

    /// Opens Settings cleanly from the panel footer.
    func openSettings() {
        Feel.soft()
        dismiss(restoreFocus: false)
        app.openSettings()
    }

    /// Toggles the Space-bar preview pane, optionally focusing a specific result first.
    func togglePreview(_ id: String? = nil) {
        if let id { select(id) }
        guard selectedResult != nil else { return }
        Feel.soft()
        light("space")
        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
            previewing.toggle()
        }
    }

    /// Lets footer hints act as real clickable buttons.
    func triggerHint(_ key: String) {
        switch key {
        case "↩": light("↩"); activateSelection()
        case "⌘C":
            light("⌘C")
            if tab == .fit {
                app.fit.copyOutputToClipboard()
            } else if tab == .ask, let answer = app.ask.latestAssistantText {
                app.ask.copyText(answer)
            } else {
                copySelection()
            }
        case "⌘P": light("⌘P"); pinSelection()
        case "⌘W": closeSelectedWindow()
        case "⌘↩":
            if tab == .ask, let answer = app.ask.latestAssistantText {
                light("⌘↩")
                app.ask.pasteIntoPreviousApp(answer)
            } else if let a = actions(for: selectedResult).first {
                light("⌘↩")
                run(a)
            }
        case "space": togglePreview()
        case "⌘G": light("⌘G"); app.grab.start()
        case "esc":
            light("esc")
            if previewing { previewing = false } else { dismiss() }
        default: break
        }
    }

    func select(_ id: String) {
        if let i = flat.firstIndex(where: { $0.id == id }) { selection = i }
    }

    /// Pointer moved onto a result. Ignored right after keyboard navigation. A fast sweep
    /// across many rows is coalesced to one update per frame, so it never falls behind.
    func hoverSelect(_ id: String) {
        guard Date().timeIntervalSince(lastKeyMove) > 0.3 else { return }
        pendingHover = id
        guard hoverFlush == nil else { return }
        hoverFlush = after(0.016) { [weak self] in
            guard let self else { return }
            self.hoverFlush = nil
            guard let id = self.pendingHover, id != self.selectedID else { return }
            withAnimation(Theme.Motion.select) { self.select(id) }
        }
    }
    private var pendingHover: String?
    private var hoverFlush: Task<Void, Never>?

    // MARK: smart actions

    /// Actions for a result (clipboard text and links only).
    func actions(for r: HoldResult?) -> [SmartAction] {
        if case .clip(let item)? = r { return SmartActions.actions(for: item, app: app) }
        return []
    }

    /// Runs an action from the panel or a toast: fold the notch away, then do it.
    func run(_ action: SmartAction) {
        Feel.tick()
        toastTask?.cancel()
        if mode == .open { dismiss(restoreFocus: true) } else if mode == .peek(.toast) { go(.collapsed) }
        after(0.12) { action.run() }
    }

    /// The pointer is over an interactive toast: keep it up until it leaves.
    func toastHovering(_ inside: Bool) {
        guard mode == .peek(.toast) else { return }
        isToastHovered = inside
        toastTask?.cancel()
        if !inside {
            toastTask = after(1.3) { [weak self] in
                guard let self, self.mode == .peek(.toast) else { return }
                self.isToastHovered = false
                self.go(.collapsed)
            }
        }
    }

    func activate(_ id: String) {
        select(id)
        activateSelection()
    }

    // MARK: result actions

    private var selected: HoldResult? { selectedResult }

    func perform(_ action: CellAction, _ id: String) {
        select(id)
        switch action {
        case .activate: activateSelection()
        case .copy: copySelection()
        case .pin: pinSelection()
        case .remove: removeSelection()
        case .reveal: revealSelection()
        case .rename: if case .session(let s)? = selected { renameSession(s) }
        case .close: closeSelectedWindow()
        case .quit: quitSelectedApp()
        case .fit: fitSelection()
        case .ask: askSelection()
        }
    }

    private func askSelection() {
        guard app.settings.askEnabled, let r = selected else { return }
        switch r {
        case .window(let w): app.ask.askAbout(window: w)
        case .clip(let c): app.ask.askAbout(clip: c)
        case .file(let f): app.ask.askAbout(file: f)
        case .session: app.ask.startFromScreen()
        }
    }

    private func fitSelection() {
        guard app.settings.fitEnabled, let r = selected else { return }
        let targetURL: URL?
        switch r {
        case .file(let f): targetURL = app.shelf.url(for: f)
        case .clip(let c):
            targetURL = c.kind == .image ? app.clipboard.imageURL(for: c) : app.clipboard.fileURLs(for: c).first
        default: targetURL = nil
        }
        guard let url = targetURL else { return }
        app.fit.start(with: url)
    }

    private func revealSelection() {
        guard let r = selected else { return }
        var urls: [URL] = []
        switch r {
        case .file(let f): if let u = app.shelf.url(for: f) { urls = [u] }
        case .clip(let c): urls = c.kind == .image ? [app.clipboard.imageURL(for: c)].compactMap { $0 } : app.clipboard.fileURLs(for: c)
        case .window(let w): dismiss(restoreFocus: false); app.windows.activate(w); return
        case .session(let s): run(.session(s)); return
        }
        guard !urls.isEmpty else { return }
        dismiss(restoreFocus: false)
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    private func sound(_ name: String) {
        guard app.settings.soundEffects else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }

    /// The notch "breathes in" while the hold gesture is pending, so the short wait feels intentional.
    func prime(_ on: Bool) {
        guard mode == .collapsed else { return }
        if on {
            guard !primed else { return }
            primed = true
            geometry = NotchGeometry.current()
            resetToNotch()
            layoutWindow(for: [.peek(.toast)])
            panel.ignoresMouseEvents = true
            panel.orderFrontRegardless()
            let n = geometry.notchSize
            withAnimation(Theme.Motion.prime) {
                bodyWidth = n.width + 24
                bodyHeight = n.height + 6
                ear = 4
                openness = 0.2
            }
        } else {
            guard primed else { return }
            primed = false
            withAnimation(.easeOut(duration: 0.18)) {
                bodyWidth = geometry.notchSize.width
                bodyHeight = geometry.notchSize.height
                ear = 0
                openness = 0
            }
            pending.append(after(0.25) { [weak self] in
                guard let self, self.mode == .collapsed, !self.primed else { return }
                self.panel.orderOut(nil)
            })
        }
    }

    /// Runs the selected result's main action after a short press animation, so you see
    /// which one you picked before the panel folds away.
    func activateSelection() {
        guard let r = selected, firingID == nil else { return }
        firingID = r.id
        Feel.tick()
        after(0.08) { [weak self] in
            guard let self else { return }
            self.firingID = nil
            self.run(r)
        }
    }

    private func run(_ r: HoldResult) {
        switch r {
        case .window(let w):
            dismiss(restoreFocus: false)
            after(0.05) { [weak self] in self?.app.windows.activate(w) }
        case .clip(let c):
            paste(c)
        case .file(let f):
            dismiss(restoreFocus: false)
            if let u = app.shelf.url(for: f) { NSWorkspace.shared.open(u) }
        case .session(let s):
            dismiss(restoreFocus: false)
            restoreWithAnimation(s)
        }
    }

    // MARK: sessions

    /// ⌘S saves every open window and tab as a session; ⌘⇧S also clears the desktop.
    func saveSession(clear: Bool) {
        guard !isSessionTransitionInFlight else { return }
        isSessionTransitionInFlight = true
        light("⌘S")
        Feel.engage()
        let wasOpen = (mode == .open)
        if wasOpen { dismiss(restoreFocus: !clear) }
        Task { [weak self] in
            guard let self else { return }
            defer { self.isSessionTransitionInFlight = false }
            var saved: WindowSession?
            if clear {
                saved = await self.saveAndSuck(wasOpen: wasOpen)
            } else {
                let wins = await self.app.windows.fetchMovableOnScreenWindows()
                var snaps: [CGWindowID: CGImage] = [:]
                if Permissions.hasScreenRecording, !wins.isEmpty {
                    for s in await SuckIntoNotch.capture(wins) { snaps[s.windowID] = s.image }
                }
                saved = await self.app.sessions.saveCurrent(from: self.app.windows, prefetched: wins, snapshots: snaps)
            }
            if let s = saved {
                let trigger = self.app.settings.trigger.label
                var actions: [SmartAction] = []
                if clear {
                    actions.append(SmartAction(id: "restore-session", title: "Restore", symbol: "arrow.uturn.backward") { [weak self] in
                        self?.restoreWithAnimation(s)
                    })
                }
                self.showToast(
                    ToastInfo(
                        title: clear ? "Saved. Desktop cleared." : "Session saved",
                        detail: "\(s.summary) · \(trigger) to bring it back",
                        symbol: "square.stack.3d.down.right.fill",
                        style: .success,
                        actions: actions,
                        opensPanelOnTap: true
                    ),
                    duration: clear ? 4.5 : 2.8
                )
            } else {
                self.showNotice(title: "Nothing to save", detail: "Open a few windows first",
                                symbol: "macwindow", style: .warning)
            }
        }
    }

    /// Save & Clear Desktop with the windows pulled into the notch.
    /// Strict flicker-free pipeline:
    /// 1. Filter to real, movable, on-screen windows and capture their snapshots up front.
    /// 2. Start saving session metadata (documents & browser tabs) BEFORE hiding so hidden
    ///    apps never refuse AX / AppleScript queries.
    /// 3. Render opaque 1:1 snapshots over the real windows and wait for the first frame.
    /// 4. Hide/minimize ALL real windows underneath the stationary snapshots (verifying against
    ///    actual on-screen CGWindowList windows with a 420ms cover budget).
    /// 5. Only once the desktop underneath is clean, glide every snapshot smoothly into the notch.
    private func saveAndSuck(wasOpen: Bool) async -> WindowSession? {
        if wasOpen {
            try? await Task.sleep(nanoseconds: 110_000_000)
        }

        var wins = await app.windows.fetchMovableOnScreenWindows()
        if wins.isEmpty {
            await app.windows.refresh()
            let me = Bundle.main.bundleIdentifier
            wins = app.windows.windows.filter { $0.bundleID != me }
        }
        guard !wins.isEmpty else { return nil }

        // 1. Capture snapshots BEFORE hiding any real window.
        //    If Screen Recording isn't granted yet (e.g. right after updating Hold), still
        //    render sleek obsidian window cards so the curved notch suction animation plays.
        var shots: [SuckIntoNotch.Shot] = []
        if !Theme.Motion.reduce {
            if Permissions.hasScreenRecording {
                shots = await SuckIntoNotch.capture(wins)
            }
            if shots.isEmpty {
                shots = SuckIntoNotch.fallbackShots(wins)
            }
        }

        var snaps: [CGWindowID: CGImage] = [:]
        for s in shots { snaps[s.windowID] = s.image }

        // 2. Kick off session save right away while apps are still visible & responsive.
        let saveTask = Task { @MainActor [weak self] () -> WindowSession? in
            guard let self else { return nil }
            return await self.app.sessions.saveCurrent(from: self.app.windows, prefetched: wins, snapshots: snaps)
        }

        // 3. Cover 1:1 -> atomically hide real windows underneath -> glide smoothly into the notch.
        var fullHideTask: Task<Void, Never>?
        await SuckIntoNotch.play(
            shots,
            onFirstFrameRendered: { [weak self] in
                guard let self else { return }
                SessionStore.clearDesktop()
                fullHideTask = Task<Void, Never> { [weak self] in
                    guard let self else { return }
                    await self.app.windows.hideWindows(wins)
                }
            },
            onSwallow: { [weak self] in self?.gulp() }
        )

        if let fullHideTask {
            await fullHideTask.value
        } else {
            SessionStore.clearDesktop()
            await app.windows.hideWindows(wins)
        }

        let saved = await saveTask.value
        await app.windows.refresh()
        return saved
    }

    /// Restore: windows are thrown out of the notch to where they were, and the real apps
    /// come back underneath just as they land. Hidden apps return instantly, so the snapshots
    /// dissolve quickly; apps that have to launch get a longer hand-over.
    private func restoreWithAnimation(_ s: WindowSession) {
        guard !isSessionTransitionInFlight else { return }
        isSessionTransitionInFlight = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isSessionTransitionInFlight = false }
            var shots: [SuckIntoNotch.Shot] = []
            if !Theme.Motion.reduce { shots = await self.app.sessions.shots(for: s) }
            let warm = self.app.sessions.allRunning(s)
            // Apps that aren't running start launching straight away; hidden ones wait to be un-hidden on landing.
            await SuckIntoNotch.playOut(shots, hold: warm ? 0.12 : 0.9,
                onLaunch: { [weak self] in
                    self?.gulp()
                    if !warm || shots.isEmpty { self?.app.sessions.restore(s) }
                },
                onLanded: { [weak self] in
                    if warm && !shots.isEmpty { self?.app.sessions.restore(s) }
                })
            self.app.sessions.focusFront(of: s)
            self.showNotice(title: "Welcome back", detail: "\u{201C}\(s.name)\u{201D} · \(s.summary)",
                            symbol: "square.stack.3d.up.fill", style: .success)
        }
    }

    /// The notch swallows: a quick swell and settle as the last window goes in.
    func gulp() {
        guard mode == .collapsed else { return }
        Feel.engage()
        prime(true)
        after(0.2) { [weak self] in self?.prime(false) }
    }

    // MARK: closing windows

    /// ⌘W or the card's ✕: closes the window and keeps the panel open, selection staying put.
    func closeSelectedWindow() {
        guard case .window(let w)? = selected else { return }
        guard Permissions.hasAccessibility else {
            dismiss(restoreFocus: false)
            after(0.18) { [weak self] in
                self?.showNotice(
                    title: "Accessibility needed",
                    detail: "Allow Hold in Settings to close windows directly",
                    symbol: "lock.shield",
                    style: .warning
                )
            }
            return
        }
        light("⌘W")
        Feel.tick()
        withAnimation(Theme.Motion.quint) {
            app.windows.close(w)
            rebuild()
            selection = min(selection, max(0, flat.count - 1))
        }
    }

    /// ⌘Q: quits the selected window's app.
    func quitSelectedApp() {
        guard case .window(let w)? = selected else { return }
        light("⌘Q")
        Feel.tick()
        withAnimation(Theme.Motion.quint) {
            app.windows.quitApp(of: w)
            rebuild()
            selection = min(selection, max(0, flat.count - 1))
        }
    }

    private func renameSession(_ s: WindowSession) {
        dismiss(restoreFocus: false)
        after(0.25) { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Rename session"
            alert.informativeText = s.summary
            let field = NSTextField(string: s.name)
            field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
            alert.accessoryView = field
            alert.addButton(withTitle: "Rename")
            alert.addButton(withTitle: "Cancel")
            alert.window.initialFirstResponder = field
            if alert.runModal() == .alertFirstButtonReturn { self?.app.sessions.rename(s.id, to: field.stringValue) }
        }
    }

    private func paste(_ item: ClipItem) {
        let cc = app.clipboard.write(item)
        app.monitor.ignore(changeCount: cc)
        dismiss(restoreFocus: true)
        sound("Tink")
        guard Permissions.hasAccessibility else {
            after(0.18) { [weak self] in
                self?.showNotice(
                    title: "Copied to clipboard",
                    detail: "Press ⌘V to paste — or allow Accessibility for 1-click paste",
                    symbol: "doc.on.clipboard.fill",
                    style: .success
                )
            }
            return
        }
        after(0.12) { KeySender.commandV() }
    }

    private func copySelection() {
        guard let r = selected else { return }
        withAnimation(Theme.Motion.pop) { copiedID = r.id }
        Feel.tick()
        switch r {
        case .clip(let c):
            app.monitor.ignore(changeCount: app.clipboard.write(c))
        case .window(let w):
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(w.title, forType: .string)
            app.monitor.ignore(changeCount: pb.changeCount)
        case .file(let f):
            guard let u = app.shelf.url(for: f) else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([u as NSURL])
            app.monitor.ignore(changeCount: pb.changeCount)
        case .session(let s):
            // Every tab's link, one per line; falls back to window titles when there are no browser tabs.
            let links = s.browserWindows.flatMap(\.tabs).map(\.url).filter { !$0.isEmpty }
            let payload = links.isEmpty
                ? s.windows.map { "\($0.appName) — \($0.title)" }.joined(separator: "\n")
                : links.joined(separator: "\n")
            guard !payload.isEmpty else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(payload, forType: .string)
            app.monitor.ignore(changeCount: pb.changeCount)
        }
        // Let the "Copied" tag land before folding away.
        after(0.42) { [weak self] in
            guard let self, self.copiedID == r.id else { return }
            self.dismiss()
            self.copiedID = nil
        }
    }

    private func removeSelection() {
        guard let r = selected else { return }
        switch r {
        case .clip(let c): app.clipboard.remove(c.id)
        case .file(let f): app.shelf.remove(f.id)
        case .session(let s): app.sessions.remove(s.id)
        case .window: return
        }
        Feel.tick()
        withAnimation(Theme.Motion.quint) {
            rebuild()
            selection = min(selection, max(0, flat.count - 1))
        }
    }

    private func pinSelection() {
        guard case .clip(let c)? = selected else { return }
        Feel.tick()
        withAnimation(Theme.Motion.pop) {
            app.clipboard.togglePin(c.id)
            rebuild()
            select("c\(c.id.uuidString)")
        }
    }

    /// Lights the matching footer keycap for a moment.
    private func light(_ key: String) {
        litTask?.cancel()
        litKey = key
        litTask = after(0.16) { [weak self] in self?.litKey = nil }
    }

    // MARK: results

    func rebuild() {
        sections = SearchEngine.sections(
            query: query,
            tab: tab,
            clipFilter: clipFilter,
            windows: app.windows.windows,
            clips: app.clipboard.items,
            files: app.shelf.files,
            sessions: app.sessions.sessions
        )
        flat = sections.flatMap(\.results)
        if selection >= flat.count { selection = max(0, flat.count - 1) }
    }

    private func move(_ d: Int) {
        guard !flat.isEmpty else { return }
        go(to: min(max(0, selection + d), flat.count - 1))
    }

    private func go(to next: Int) {
        lastKeyMove = Date()
        guard next != selection, flat.indices.contains(next) else { return }
        withAnimation(Theme.Motion.select) { selection = next }
        if holdActive { movedDuringHold = true }
    }

    // MARK: spatial arrow keys

    private enum Arrow { case left, right, up, down }

    /// How many columns a grid section lays out at the panel's current width
    /// (mirrors the adaptive GridItems in PanelView).
    private func columns(_ style: SectionStyle) -> Int {
        let width = targetSize(.open).width - 40
        switch style {
        case .cards: return max(1, Int((width + 12) / (184 + 12)))
        case .sessionCards, .tiles: return 2
        case .rows: return 1
        }
    }

    /// Arrow keys follow the layout: ←/→ walk across a row of window cards or file tiles,
    /// ↑/↓ go down rows and from one section into the next (windows → sessions → clipboard
    /// → files), landing in the same column where there is one.
    private func moveSpatial(_ arrow: Arrow) {
        guard !flat.isEmpty else { return }
        // Where each section starts in the flat list.
        var starts: [Int] = []
        var n = 0
        for sec in sections { starts.append(n); n += sec.results.count }
        guard let si = starts.lastIndex(where: { $0 <= selection }) else { return }
        let sec = sections[si], start = starts[si], count = sec.results.count
        let cols = columns(sec.style)
        let local = selection - start
        let row = local / cols, col = local % cols
        let lastRow = (count - 1) / cols

        switch arrow {
        case .left:
            if sec.style != .rows, col > 0 { go(to: selection - 1) }
        case .right:
            if sec.style != .rows, col < cols - 1, local + 1 < count { go(to: selection + 1) }
        case .down:
            if row < lastRow {
                go(to: start + min(local + cols, count - 1))
            } else if si + 1 < sections.count {
                let next = sections[si + 1], nCols = columns(next.style)
                go(to: starts[si + 1] + min(nCols > 1 ? col : 0, next.results.count - 1))
            }
        case .up:
            if row > 0 {
                go(to: selection - cols)
            } else if si > 0 {
                let prev = sections[si - 1], pCols = columns(prev.style)
                let pCount = prev.results.count
                if pCols > 1 {
                    let pLastRow = (pCount - 1) / pCols
                    go(to: starts[si - 1] + min(pLastRow * pCols + min(col, pCols - 1), pCount - 1))
                } else {
                    go(to: starts[si - 1] + pCount - 1)
                }
            }
        }
    }

    // MARK: keyboard

    /// Returns true when the key was handled and should not reach the search field.
    private func handleKey(_ e: NSEvent) -> Bool {
        guard mode == .open, e.window === panel || holdActive else { return false }
        let f = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let isCustomStage = (tab == .fit || tab == .ask) && query.isEmpty
        let isAskHome = (tab == .ask && query.isEmpty)
        switch e.keyCode {
        case 53:                                              // esc
            light("esc")
            if !query.isEmpty {
                query = ""
            } else if isAskHome && app.ask.isStreaming {
                app.ask.stopStreaming()
            } else if tab == .fit && app.fit.showingMoreApps {
                withAnimation(Theme.Motion.select) { app.fit.showingMoreApps = false }
            } else if previewing {
                previewing = false
            } else {
                dismiss()
            }
            return true
        case 49 where !isCustomStage && query.isEmpty && f.isEmpty && selectedResult != nil: // space
            light("space")
            previewing.toggle(); return true
        case 125 where !isCustomStage: light("←↑↓→"); moveSpatial(.down); return true  // ↓
        case 126 where !isCustomStage: light("←↑↓→"); moveSpatial(.up); return true    // ↑
        // ←/→ only while the search box is empty (or keys are held), so they still move the text cursor.
        case 124 where !isCustomStage && (holdActive || query.isEmpty): light("←↑↓→"); moveSpatial(.right); return true
        case 123 where !isCustomStage && (holdActive || query.isEmpty): light("←↑↓→"); moveSpatial(.left); return true
        case 48 where !isCustomStage: light("←↑↓→"); move(f.contains(.shift) ? -1 : 1); return true // tab: straight through the list
        case 36 where isAskHome && f == .command, 76 where isAskHome && f == .command: // ⌘↩ in Ask: paste latest answer
            if let answer = app.ask.latestAssistantText {
                light("⌘↩")
                app.ask.pasteIntoPreviousApp(answer)
                return true
            }
            return false
        case 36 where !isCustomStage && f == .command, 76 where !isCustomStage && f == .command:     // ⌘↩: the first smart action
            if let a = actions(for: selectedResult).first { light("⌘↩"); run(a) }
            return true
        case 36 where !isCustomStage, 76 where !isCustomStage:
            light("↩")
            if selectedResult != nil {
                activateSelection()
            } else {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !q.isEmpty && app.settings.askEnabled {
                    query = ""
                    app.ask.startFromScreen(initialPrompt: q)
                }
            }
            return true // return
        case 51 where !isCustomStage && f == .command: removeSelection(); return true // ⌘⌫
        default: break
        }
        // G while holding the trigger keys, or ⌘G: grab text from the screen.
        if e.charactersIgnoringModifiers?.lowercased() == "g", f == .command || (holdActive && !f.contains(.shift)) {
            light("⌘G")
            app.grab.start()
            return true
        }
        if f == [.command, .shift], e.charactersIgnoringModifiers?.lowercased() == "s" {
            saveSession(clear: true)
            return true
        }
        guard f == .command, let ch = e.charactersIgnoringModifiers?.lowercased() else { return false }
        switch ch {
        case "1", "2", "3", "4", "5":
            guard let idx = Int(ch), idx >= 1, idx <= visibleTabs.count else { return false }
            let nextTab = visibleTabs[idx - 1]
            if !query.isEmpty { query = "" }
            previewing = false
            withAnimation(Theme.Motion.select) { tab = nextTab }
            if nextTab == .ask {
                after(0.12) { [weak self] in self?.app.ask.focusComposer() }
            }
        case "c":
            if let editor = panel.firstResponder as? NSTextView, editor.selectedRange().length > 0 { return false }
            light("⌘C")
            if tab == .fit && query.isEmpty {
                app.fit.copyOutputToClipboard()
            } else if isAskHome, let answer = app.ask.latestAssistantText {
                app.ask.copyText(answer)
            } else {
                copySelection()
            }
        case "p": light("⌘P"); pinSelection()
        case "k": light("⌘K"); app.collect.toggle()
        case "s": saveSession(clear: false)
        case "w":
            guard case .window? = selected else { return false }
            closeSelectedWindow()
        case "q":
            guard case .window? = selected else { return false }
            quitSelectedApp()
        case ",": dismiss(); app.openSettings()
        default: return false
        }
        return true
    }

    // MARK: notch hot zone

    private func notchClicked() {
        if mode == .peek(.tray) { open(); return }
        toggle()
    }

    private func notchHovered(_ inside: Bool) {
        hoverTask?.cancel()
        guard inside, app.settings.hoverToPeek, mode == .collapsed else { return }
        hoverTask = after(0.3) { [weak self] in self?.open() }
    }

    private func dragEntered() {
        dragExitTask?.cancel()
        dropMessage = nil
        dragHoverFit = false
        if mode != .peek(.shelfDrop) {
            if mode == .open { handBackFocus(activatePrevious: false) }
            go(.peek(.shelfDrop))
        }
        // Grow the drop target to cover the strip the user sees.
        let s = targetSize(.peek(.shelfDrop))
        let g = NotchGeometry.primary()
        hotZone.setFrame(NSRect(x: g.notchRect.midX - s.width / 2, y: g.screenFrame.maxY - s.height,
                                width: s.width, height: s.height), display: true)
    }

    private func dragMoved(overFit: Bool) {
        let next = app.settings.fitEnabled && overFit
        if next != dragHoverFit {
            withAnimation(Theme.Motion.select) { dragHoverFit = next }
            Feel.soft()
        }
    }

    private func dragExited() {
        dragExitTask?.cancel()
        dragHoverFit = false
        dragExitTask = after(0.3) { [weak self] in
            guard let self, self.mode == .peek(.shelfDrop) else { return }
            self.placeHotZone()
            self.go(self.app.collect.isActive ? .peek(.tray) : .collapsed)
        }
    }

    private func dropped(_ urls: [URL], fit: Bool) -> Bool {
        dragExitTask?.cancel()
        dragHoverFit = false
        placeHotZone()
        if fit && app.settings.fitEnabled, let first = urls.first {
            app.fit.start(with: first)
            return true
        }
        let n = app.shelf.add(urls)
        dropMessage = n == 0 ? "Already held" : (n == 1 ? "Holding 1 file" : "Holding \(n) files")
        after(1.0) { [weak self] in
            guard let self, self.mode == .peek(.shelfDrop) else { return }
            self.go(self.app.collect.isActive ? .peek(.tray) : .collapsed)
        }
        return !urls.isEmpty
    }

    private func placeHotZone() {
        let g = NotchGeometry.primary()
        hotZone.setFrame(g.notchRect, display: true)
    }

    private func screensChanged() {
        placeHotZone()
        if mode == .collapsed { resetToNotch() }
    }

    // MARK: state machine

    func targetSize(_ m: NotchMode) -> CGSize {
        let n = geometry.notchSize
        let sw = geometry.screenFrame.width, sh = geometry.screenFrame.height
        switch m {
        case .collapsed: return n
        case .peek(.toast):
            let wide = !(toast?.actions.isEmpty ?? true)
            let hasVisual = toast?.image != nil || toast?.swatch != nil
            return CGSize(
                width: max(n.width + (wide ? 360 : (hasVisual ? 200 : 176)), wide ? 560 : 376),
                height: n.height + 56
            )
        case .peek(.tray): return CGSize(width: max(n.width + 420, 640), height: n.height + 100)
        case .peek(.shelfDrop):
            return CGSize(width: max(n.width + (app.settings.fitEnabled ? 390 : 340), app.settings.fitEnabled ? 580 : 540), height: n.height + 114)
        case .open:
            return CGSize(width: min(Theme.Notch.openWidth, sw * 0.9),
                          height: min(n.height + Theme.Notch.openHeight, sh * 0.82))
        }
    }

    private func radius(_ m: NotchMode) -> CGFloat {
        switch m {
        case .collapsed: return geometry.collapsedRadius
        case .peek: return Theme.Notch.radiusPeek
        case .open: return Theme.Notch.radiusOpen
        }
    }

    private func go(_ new: NotchMode) {
        guard new != mode else { return }
        let old = mode
        mode = new
        pending.forEach { $0.cancel() }
        pending.removeAll()
        hoverTask?.cancel()

        if old == .collapsed {
            if !primed {
                geometry = new == .peek(.shelfDrop) ? NotchGeometry.primary() : NotchGeometry.current()
                resetToNotch()
            }
            primed = false
        }
        layoutWindow(for: [old, new])

        if new == .collapsed {
            panel.ignoresMouseEvents = true
        } else {
            let interactiveToast = new == .peek(.toast) && (!(toast?.actions.isEmpty ?? true) || (toast?.opensPanelOnTap ?? false))
            panel.ignoresMouseEvents = new == .peek(.shelfDrop) || (new == .peek(.toast) && !interactiveToast)
            panel.orderFrontRegardless()
        }
        if new == .open {
            panel.makeKeyAndOrderFront(nil)
        }

        let size = targetSize(new)
        let closing = new == .collapsed
        let hadContent = contentVisible
        if hadContent { withAnimation(Theme.Motion.contentOut) { contentVisible = false } }

        schedule(hadContent ? 0.08 : 0) { [self] in
            shown = new
            // Focus the search field right away (unless opening directly onto Ask, which focuses its composer).
            if new == .open && tab != .ask { focusToken += 1 }
            let anim = closing ? Theme.Motion.close : Theme.Motion.open
            withAnimation(anim) {
                bodyWidth = size.width
                bottomRadius = radius(new)
                ear = closing ? 0 : Theme.Notch.earOpen
                openness = closing ? 0 : 1
            }
            schedule(closing ? 0 : 0.04) { [self] in
                withAnimation(anim) { bodyHeight = size.height }
            }
            if !closing {
                schedule(new == .open ? 0.17 : 0.12) { [self] in
                    withAnimation(Theme.Motion.contentIn) { contentVisible = true }
                }
            }
            schedule(0.6) { [self] in settle() }
        }
    }

    private func schedule(_ s: Double, _ work: @escaping @MainActor () -> Void) {
        if s <= 0 { work(); return }
        pending.append(after(s, work))
    }

    /// After an animation, shrink the window to just what the current state needs
    /// (so it never blocks clicks it doesn't have to), or hide it when collapsed.
    private func settle() {
        if mode == .collapsed {
            panel.orderOut(nil)
            shown = .collapsed
        } else {
            layoutWindow(for: [mode])
        }
    }

    private func resetToNotch() {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            bodyWidth = geometry.notchSize.width
            bodyHeight = geometry.notchSize.height
            bottomRadius = geometry.collapsedRadius
            ear = 0
            openness = 0
            contentVisible = false
        }
    }

    /// Sizes the (transparent) window to hold every given state plus room for the floating
    /// hardware satellite orbs and soft ambient shadow, centred on the notch.
    private func layoutWindow(for modes: [NotchMode]) {
        let sizes = modes.map(targetSize)
        let padX: CGFloat = modes.contains(.open) ? (Theme.Notch.orbSize + Theme.Notch.orbGap + 34) : 36
        let padY: CGFloat = modes.contains(.open) ? 68 : 44
        let w = (sizes.map(\.width).max() ?? 0) + 2 * Theme.Notch.earOpen + 2 * padX
        let h = (sizes.map(\.height).max() ?? 0) + padY
        let W = (w / 2).rounded(.up) * 2
        panel.setFrame(NSRect(x: geometry.notchRect.midX - W / 2, y: geometry.screenFrame.maxY - h, width: W, height: h),
                       display: true)
    }

    /// The panel takes keyboard focus without activating Hold. Before leaving the open
    /// state, give focus back so typing and ⌘V land in the app you were using.
    private func handBackFocus(activatePrevious: Bool) {
        if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        if activatePrevious { previousApp?.activate(options: []) }
    }
}
