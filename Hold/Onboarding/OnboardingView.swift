// OWNER: Gemini task 3 (this is Claude's working stub — keep the struct name and init parameters).
import SwiftUI

/// First-launch window: permissions + "hold ⌥⌘ now" tip. Hosted by Claude in a 560×620 window.
struct OnboardingView: View {
    @ObservedObject var events: GestureEvents
    @ObservedObject var settings: AppSettings
    var onFinish: () -> Void

    @State private var ax = Permissions.hasAccessibility
    @State private var sr = Permissions.hasScreenRecording
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 18) {
            Text("Welcome to Hold").font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.label1)
            row("Accessibility", "Paste, paste in order, and the hold gesture.", ax) { Permissions.promptAccessibility(); Permissions.openAccessibilitySettings() }
            row("Screen Recording", "Live window thumbnails.", sr) { Permissions.requestScreenRecording(); Permissions.openScreenRecordingSettings() }
            Text(events.holdCount > 0 ? "Nice. That's Hold." : "Now hold \(settings.trigger.label)")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(events.holdCount > 0 ? Theme.success : Theme.label2)
            Button("Done") { settings.onboardingDone = true; onFinish() }
        }
        .padding(32)
        .frame(width: 560, height: 620)
        .background(Color.black)
        .onReceive(tick) { _ in ax = Permissions.hasAccessibility; sr = Permissions.hasScreenRecording }
    }

    private func row(_ title: String, _ detail: String, _ ok: Bool, _ action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.label1)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.label2)
            }
            Spacer()
            if ok { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success) } else { Button("Allow", action: action) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardFill))
    }
}
