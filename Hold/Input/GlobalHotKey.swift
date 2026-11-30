import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut (e.g. ⌥⌘G) via Carbon's hot-key API. It works from any
/// app, needs no permission, and the key press is consumed so the app underneath never sees it.
final class GlobalHotKey {
    private var ref: EventHotKeyRef?
    private let id: UInt32
    private let action: () -> Void

    private static var handlerInstalled = false
    private static var actions: [UInt32: () -> Void] = [:]
    private static let signature: OSType = 0x484F_4C44 // "HOLD"

    /// `keyCode` is a virtual key code such as `kVK_ANSI_G`.
    init(id: UInt32, keyCode: Int, modifiers: NSEvent.ModifierFlags, action: @escaping () -> Void) {
        self.id = id
        self.action = action
        Self.installHandler()
        Self.actions[id] = action
        register(keyCode: keyCode, modifiers: modifiers)
    }

    /// Re-binds the same action to a new key combination.
    func register(keyCode: Int, modifiers: NSEvent.ModifierFlags) {
        unregister()
        var mods: UInt32 = 0
        if modifiers.contains(.command) { mods |= UInt32(cmdKey) }
        if modifiers.contains(.option) { mods |= UInt32(optionKey) }
        if modifiers.contains(.control) { mods |= UInt32(controlKey) }
        if modifiers.contains(.shift) { mods |= UInt32(shiftKey) }
        let hkID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), mods, hkID, GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("Hold: couldn't register hot key \(id) (status \(status))") }
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    deinit {
        unregister()
        Self.actions[id] = nil
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard err == noErr, hk.signature == GlobalHotKey.signature else { return OSStatus(eventNotHandledErr) }
            let id = hk.id
            DispatchQueue.main.async { GlobalHotKey.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
