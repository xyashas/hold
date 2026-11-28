// OWNER: Gemini task 3 (this is Claude's working stub — keep the struct name and init parameters).
import SwiftUI

/// Settings window content. Hosted by Claude in a 560×480 window.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardStore

    var body: some View {
        Form {
            Picker("Open Hold by holding", selection: $settings.trigger) {
                ForEach(TriggerKeys.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Hover over the notch to open", isOn: $settings.hoverToPeek)
            Toggle("Show a toast when something is copied", isOn: $settings.copyToasts)
            Toggle("Launch at login", isOn: $settings.launchAtLogin)
            Picker("Keep clipboard items", selection: $settings.historyLimit) {
                ForEach(AppSettings.historyLimitOptions, id: \.self) { Text($0 == 0 ? "Unlimited" : "\($0)").tag($0) }
            }
            Button("Clear history (keeps pinned)") { clipboard.clear(keepPinned: true) }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 480)
    }
}
