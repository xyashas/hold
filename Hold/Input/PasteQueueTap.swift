import AppKit

/// An event tap that sees every ⌘V while paste-in-order is on. Before the keystroke reaches
/// the app, `onPaste` puts the next tray item on the pasteboard, so each ⌘V pastes the next
/// thing you collected. The tap only exists while the tray has items.
final class PasteQueueTap {
    /// Called on the main thread, synchronously, before the ⌘V is delivered.
    var onPaste: (() -> Void)?
    private(set) var isRunning = false

    fileprivate var tap: CFMachPort?
    private var source: CFRunLoopSource?

    /// Returns false when the tap can't be created (no Accessibility permission).
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: pasteTapCallback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = t
        let s = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        source = s
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        isRunning = true
        return true
    }

    func stop() {
        if let t = tap {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
        isRunning = false
    }

    deinit { stop() }

    fileprivate func reenable() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
    }
}

private func pasteTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let me = Unmanaged<PasteQueueTap>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        me.reenable()
        return Unmanaged.passUnretained(event)
    }
    guard type == .keyDown,
          event.getIntegerValueField(.keyboardEventKeycode) == Int64(KeySender.vKey),
          event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
          event.getIntegerValueField(.eventSourceUserData) != KeySender.marker else {
        return Unmanaged.passUnretained(event)
    }
    let f = event.flags
    if f.contains(.maskCommand), !f.contains(.maskShift), !f.contains(.maskAlternate), !f.contains(.maskControl) {
        me.onPaste?()
    }
    return Unmanaged.passUnretained(event)
}
