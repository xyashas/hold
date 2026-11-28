import Foundation

/// Runs `work` on the main actor after `seconds`. Cancel the returned task to skip it.
@MainActor @discardableResult
func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    Task { @MainActor in
        if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
        guard !Task.isCancelled else { return }
        work()
    }
}
