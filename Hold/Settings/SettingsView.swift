// OWNER: Gemini task 3. Integrated by Claude unchanged.
import AppKit
import os
import SwiftUI

/// Settings window content. Hosted by Claude in a 560×480 window.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardStore

    @State private var showClearConfirmation = false
    @State private var hasAccessibility = Permissions.hasAccessibility
    @State private var hasScreenRecording = Permissions.hasScreenRecording

    private static let logger = Logger(subsystem: "app.hold.Hold", category: "Settings")

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            clipboardTab
                .tabItem {
                    Label("Clipboard", systemImage: "doc.on.clipboard")
                }

            permissionsTab
                .tabItem {
                    Label("Permissions", systemImage: "lock.shield")
                }
        }
        .frame(width: 560, height: 480)
        .task {
            refreshPermissions()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                refreshPermissions()
            }
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section {
                Picker("Open Hold by holding", selection: $settings.trigger) {
                    ForEach(TriggerKeys.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
            }

            Section {
                Toggle("Hover over the notch to open", isOn: $settings.hoverToPeek)
                Toggle("Show a toast when something is copied", isOn: $settings.copyToasts)
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Start Collect when I copy a few things in a row", isOn: $settings.autoCollect)
                    Text("Copy two different things without pasting in between, and ⌘V pastes them back in the order you copied them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Launch at login", isOn: $settings.launchAtLogin)
                Toggle("Play soft sounds on open and paste", isOn: $settings.soundEffects)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Clipboard Tab

    private var clipboardTab: some View {
        Form {
            Section {
                Picker("History limit", selection: $settings.historyLimit) {
                    ForEach(AppSettings.historyLimitOptions, id: \.self) { limit in
                        Text(limit == 0 ? "Unlimited" : "\(limit)").tag(limit)
                    }
                }

                HStack {
                    Text("\(clipboard.items.count) items kept")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear history…", role: .destructive) {
                        showClearConfirmation = true
                    }
                    .disabled(clipboard.items.isEmpty)
                }
            }

            Section {
                if settings.excludedBundleIDs.isEmpty {
                    Text("No excluded apps.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(settings.excludedBundleIDs, id: \.self) { bundleID in
                        excludedAppRow(bundleID: bundleID)
                    }
                }

                HStack {
                    Menu {
                        let candidates = runningAppsAvailableToExclude()
                        if candidates.isEmpty {
                            Text("No other running apps")
                        } else {
                            ForEach(candidates, id: \.bundleID) { app in
                                Button {
                                    addExcludedApp(app.bundleID)
                                } label: {
                                    Text(app.name)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("Add excluded app")

                    Spacer()

                    Button("Reset to defaults") {
                        settings.excludedBundleIDs = AppSettings.defaultExcludedApps
                        Self.logger.info("Reset excluded apps to defaults")
                    }
                    .disabled(settings.excludedBundleIDs == AppSettings.defaultExcludedApps)
                }
            } header: {
                Text("Excluded Apps")
            } footer: {
                Text("Copies made in these apps are never saved to Hold.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .alert("Clear Clipboard History?", isPresented: $showClearConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) {
                clipboard.clear(keepPinned: true)
                Self.logger.info("Cleared clipboard history (keeping pinned items)")
            }
        } message: {
            Text("Unpinned clipboard items will be removed. Pinned items will be kept.")
        }
    }

    // MARK: - Permissions Tab

    private var permissionsTab: some View {
        Form {
            Section {
                permissionRow(
                    title: "Accessibility",
                    detail: "Paste back, paste in order, and the hold gesture.",
                    granted: hasAccessibility
                ) {
                    Permissions.openAccessibilitySettings()
                }

                permissionRow(
                    title: "Screen Recording",
                    detail: "Live thumbnails of your windows.",
                    granted: hasScreenRecording
                ) {
                    Permissions.openScreenRecordingSettings()
                }
            } footer: {
                Text("Hold works on your Mac only. Nothing you copy ever leaves it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Permissions stuck?")
                        Text("If a switch is on in System Settings but Hold still asks, an older copy of Hold is holding it. This clears those entries and asks again. Screen Recording needs Hold to reopen afterwards.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Reset and Ask Again") { Permissions.resetAndAskAgain() }
                }
                if Permissions.isTranslocated {
                    HStack {
                        Text("Hold is running from Downloads, so macOS won't keep its permissions.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("Move to Applications") { Permissions.moveToApplicationsAndRelaunch() }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Subviews & Helpers

    private func excludedAppRow(bundleID: String) -> some View {
        HStack(spacing: 10) {
            if let nsImage = AppIcons.icon(bundleID: bundleID) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(displayName(for: bundleID))
                    .lineLimit(1)
                if displayName(for: bundleID) != bundleID {
                    Text(bundleID)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                removeExcludedApp(bundleID)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(displayName(for: bundleID))")
        }
    }

    private func permissionRow(
        title: String,
        detail: String,
        granted: Bool,
        openAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(granted ? Theme.success : Theme.warning)
                .accessibilityLabel(granted ? "Granted" : "Not granted")

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button("Open System Settings", action: openAction)
        }
        .padding(.vertical, 2)
    }

    private func displayName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return bundleID
        }
        let name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name
    }

    private func runningAppsAvailableToExclude() -> [(bundleID: String, name: String)] {
        let excluded = Set(settings.excludedBundleIDs)
        let selfBundleID = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var result: [(bundleID: String, name: String)] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  bundleID != selfBundleID,
                  !excluded.contains(bundleID),
                  seen.insert(bundleID).inserted
            else {
                continue
            }
            let name = app.localizedName ?? displayName(for: bundleID)
            result.append((bundleID: bundleID, name: name))
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func addExcludedApp(_ bundleID: String) {
        guard !settings.excludedBundleIDs.contains(bundleID) else { return }
        settings.excludedBundleIDs.append(bundleID)
        Self.logger.info("Added excluded app: \(bundleID, privacy: .public)")
    }

    private func removeExcludedApp(_ bundleID: String) {
        settings.excludedBundleIDs.removeAll { $0 == bundleID }
        Self.logger.info("Removed excluded app: \(bundleID, privacy: .public)")
    }

    private func refreshPermissions() {
        let ax = Permissions.hasAccessibility
        let sr = Permissions.hasScreenRecording
        if ax != hasAccessibility {
            hasAccessibility = ax
        }
        if sr != hasScreenRecording {
            hasScreenRecording = sr
        }
    }
}
