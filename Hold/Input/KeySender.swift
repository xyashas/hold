import CoreGraphics

/// Synthetic keystrokes. Needs Accessibility permission.
enum KeySender {
    /// Stamped on Hold's own events so the paste-queue tap can tell them apart.
    static let marker: Int64 = 0x484F_4C44 // "HOLD"
    static let vKey: CGKeyCode = 9

    static func commandV() {
        let src = CGEventSource(stateID: .hidSystemState)
        for isDown in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: isDown) else { continue }
            e.flags = .maskCommand
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            e.post(tap: .cgAnnotatedSessionEventTap)
        }
    }
}
