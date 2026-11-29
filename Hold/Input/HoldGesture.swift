import AppKit

/// Detects "hold the trigger modifiers". Fires `onHold` after 170 ms with no other key or
/// click in between (so system shortcuts like ⌥⌘Esc never open Hold), and `onRelease`
/// when the modifiers are let go after a hold fired.
@MainActor final class HoldGesture {
    var trigger: NSEvent.ModifierFlags = [.option, .command]
    var onHold: (() -> Void)?
    var onRelease: (() -> Void)?
    /// true when the trigger goes down (before the 200 ms wait), false if it's cancelled or let go early.
    var onPrime: ((Bool) -> Void)?

    /// True between `onHold` and `onRelease`.
    private(set) var isHeld = false

    private var down = false
    private var cancelled = false
    private var timer: Task<Void, Never>?
    private var monitors: [Any] = []

    func start() {
        guard monitors.isEmpty else { return }
        let flags: (NSEvent) -> Void = { [weak self] e in
            let f = e.modifierFlags
            MainActor.assumeIsolated { self?.flagsChanged(f) }
        }
        let interrupt: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.interrupt() }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: flags) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown], handler: interrupt) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { e in flags(e); return e }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown], handler: { e in interrupt(e); return e }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func flagsChanged(_ raw: NSEvent.ModifierFlags) {
        let relevant = raw.intersection([.command, .option, .control, .shift])
        if relevant == trigger {
            guard !down else { return }
            down = true
            cancelled = false
            onPrime?(true)
            timer?.cancel()
            timer = after(0.17) { [weak self] in
                guard let self, self.down, !self.cancelled else { return }
                self.isHeld = true
                self.onHold?()
            }
        } else if down {
            down = false
            timer?.cancel()
            if isHeld {
                isHeld = false
                onRelease?()
            } else {
                onPrime?(false)
            }
        }
    }

    /// Another key or a click during the 200 ms wait means the user is doing a shortcut.
    /// Also called when a Hold shortcut (like ⌥⌘G) fires, so the panel doesn't open as well.
    func interrupt() {
        guard down, !isHeld else { return }
        cancelled = true
        timer?.cancel()
        onPrime?(false)
    }
}
