// OWNER: Gemini task 3. Polished to match Hold's obsidian + violet aesthetic.
import AppKit
import os
import SwiftUI

/// Settings window content. Hosted in a dark obsidian 580×540 window.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardStore
    var onShowOnboarding: (() -> Void)? = nil

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    private enum Tab: String, CaseIterable, Identifiable {
        case general = "General"
        case ask = "Ask"
        case clipboard = "Clipboard"
        case permissions = "Permissions"

        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .general: return "gearshape.fill"
            case .ask: return "sparkles"
            case .clipboard: return "doc.on.clipboard.fill"
            case .permissions: return "lock.shield.fill"
            }
        }
    }

    @State private var tab: Tab = .general
    @State private var showClearConfirmation = false
    @State private var hasAccessibility = Permissions.hasAccessibility
    @State private var hasScreenRecording = Permissions.hasScreenRecording
    @State private var ollamaModels: [String] = []
    @State private var checkingOllama = false
    @Namespace private var tabNS

    private static let logger = Logger(subsystem: "app.hold.Hold", category: "Settings")

    var body: some View {
        ZStack(alignment: .top) {
            Theme.panelFill.ignoresSafeArea()
            RadialGradient(
                colors: [Theme.accent.opacity(0.18), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                header
                    .padding(.top, 34)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)

                Rectangle().fill(Theme.separator).frame(height: 1)

                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        switch tab {
                        case .general: generalTab
                        case .ask: askTab
                        case .clipboard: clipboardTab
                        case .permissions: permissionsTab
                        }
                    }
                    .padding(24)
                }
            }
        }
        .frame(width: 580, height: 540)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .task {
            refreshPermissions()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                refreshPermissions()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Settings")
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(Theme.label1)

            Spacer()

            HStack(spacing: 4) {
                ForEach(Tab.allCases) { t in
                    let active = tab == t
                    Button {
                        Feel.soft()
                        withAnimation(Theme.Motion.select) { tab = t }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: t.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(active ? Theme.accentTop : Theme.label3)
                            Text(t.rawValue)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(active ? Theme.label1 : Theme.label2)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background {
                            if active {
                                Capsule()
                                    .fill(Theme.cardHoverGradient)
                                    .overlay(Capsule().strokeBorder(Theme.specularBorder, lineWidth: 1))
                                    .matchedGeometryEffect(id: "settingsTab", in: tabNS)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.white.opacity(0.05)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("HOLD GESTURE")
            VStack(alignment: .leading, spacing: 10) {
                Text("Hold these two keys anywhere to grow Hold out of the notch:")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.label2)

                HStack(spacing: 10) {
                    ForEach(TriggerKeys.allCases) { option in
                        let selected = settings.trigger == option
                        Button {
                            Feel.tick()
                            withAnimation(Theme.Motion.select) { settings.trigger = option }
                        } label: {
                            VStack(spacing: 8) {
                                HStack(spacing: 5) {
                                    ForEach(option.symbols, id: \.self) { sym in
                                        Keycap(label: sym, size: 28, lit: selected)
                                    }
                                }
                                Text(triggerName(option))
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Theme.label1 : Theme.label3)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(selected ? AnyShapeStyle(Theme.selectionGradient) : AnyShapeStyle(Theme.cardGradient))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                            )
                            .shadow(color: Theme.accent.opacity(selected ? 0.25 : 0), radius: 10)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
            .padding(16)
            .background(settingsCardBackground)

            sectionTitle("EXPERIENCE")
            VStack(spacing: 0) {
                toggleRow(
                    title: "Hover over the notch to open",
                    detail: "Rest your pointer over the notch for a beat to open Hold.",
                    isOn: $settings.hoverToPeek
                )
                cardDivider
                toggleRow(
                    title: "Copy toasts",
                    detail: "Drop a live preview & smart action pill from the notch when you copy.",
                    isOn: $settings.copyToasts
                )
                cardDivider
                toggleRow(
                    title: "Auto-Collect copy bursts",
                    detail: "Copy two things in a row and ⌘V pastes them back in order.",
                    isOn: $settings.autoCollect
                )
                cardDivider
                toggleRow(
                    title: "Fit files to app limits",
                    detail: "Show the Drop to Fit bay on the notch and Fit actions on Shelf files.",
                    isOn: $settings.fitEnabled
                )
                if settings.fitEnabled {
                    cardDivider
                    toggleRow(
                        title: "Auto-detect active app limit",
                        detail: "Automatically target the frontmost app or tab (Discord, Gmail, Slack, GitHub…).",
                        isOn: $settings.fitAutoDetectApp
                    )
                }
                cardDivider
                toggleRow(
                    title: "Hide from screen share & recording",
                    detail: "Stay invisible on Zoom, Meet, and screen recordings. Turn off briefly to record Hold demos.",
                    isOn: $settings.hideFromScreenCapture
                )
                cardDivider
                toggleRow(
                    title: "Launch at login",
                    detail: "Start Hold automatically when you log in to your Mac.",
                    isOn: $settings.launchAtLogin
                )
                cardDivider
                toggleRow(
                    title: "Soft sound effects",
                    detail: "Play subtle audio cues when opening Hold and pasting.",
                    isOn: $settings.soundEffects
                )
            }
            .background(settingsCardBackground)

            HStack {
                Text("Hold v\(appVersion)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.label3)
                Spacer()
                if let onShowOnboarding {
                    Button {
                        Feel.soft()
                        onShowOnboarding()
                    } label: {
                        Text("Welcome & Setup…")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.accentTop)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
    }

    // MARK: - Ask Tab

    private var askTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("ASK YOUR SCREEN")
            VStack(spacing: 0) {
                toggleRow(
                    title: "Enable Ask Your Screen",
                    detail: "Press \(settings.trigger.label)A from any app — or open the Ask tab — to ask about what\u{2019}s on screen.",
                    isOn: $settings.askEnabled
                )
            }
            .background(settingsCardBackground)

            if settings.askEnabled {
                sectionTitle("AI ENGINE")
                VStack(alignment: .leading, spacing: 12) {
                    Text("Choose how Hold answers questions. Hold Cloud works out of the box with no API key.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.label2)

                    HStack(spacing: 10) {
                        ForEach(AskBackendMode.allCases) { mode in
                            let selected = settings.askBackendMode == mode
                            Button {
                                Feel.tick()
                                withAnimation(Theme.Motion.select) { settings.askBackendMode = mode }
                                if mode == .localOllama { refreshOllama() }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 7) {
                                        Image(systemName: mode == .cloud ? "sparkles" : "desktopcomputer")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(selected ? Theme.accentTop : Theme.label2)
                                        Text(mode.title)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(selected ? Theme.label1 : Theme.label2)
                                        Spacer(minLength: 0)
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 14))
                                                .foregroundStyle(Theme.accentTop)
                                        }
                                    }
                                    Text(mode.subtitle)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.label3)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(13)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(selected ? AnyShapeStyle(Theme.selectionGradient) : AnyShapeStyle(Theme.cardGradient))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                                )
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(16)
                .background(settingsCardBackground)

                if settings.askBackendMode == .localOllama {
                    sectionTitle("LOCAL OLLAMA")
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(ollamaModels.isEmpty ? Theme.warning : Theme.success)
                                    .frame(width: 7, height: 7)
                                Text(checkingOllama
                                     ? "Checking Ollama…"
                                     : (ollamaModels.isEmpty ? "Ollama not detected" : "Connected · \(ollamaModels.count) model\(ollamaModels.count == 1 ? "" : "s")"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(Theme.label1)
                            }
                            Spacer()
                            Button {
                                Feel.soft()
                                refreshOllama()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .bold))
                                    Text("Refresh").font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(Theme.label1)
                                .padding(.horizontal, 10).frame(height: 25)
                                .background(Capsule().fill(Theme.cardGradient))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
                            }
                            .buttonStyle(PressableStyle())
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Server URL")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Theme.label3)
                            TextField(AskPrompts.defaultOllamaURL, text: $settings.askOllamaURL)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundStyle(Theme.label1)
                                .padding(.horizontal, 11).frame(height: 32)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.8))
                        }

                        if !ollamaModels.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Model (leave Auto to prefer vision models)")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.label3)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ollamaModelPill(title: "Auto", value: "")
                                        ForEach(ollamaModels, id: \.self) { name in
                                            ollamaModelPill(title: name, value: name)
                                        }
                                    }
                                }
                            }
                        } else {
                            Text("Run `ollama pull qwen2.5vl:7b` in Terminal so Hold can read screenshots completely offline.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.label3)
                        }
                    }
                    .padding(16)
                    .background(settingsCardBackground)
                    .onAppear { refreshOllama() }
                }

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.success)
                        .padding(.top, 1)
                    Text("Hold never records in the background. A frame is only captured the moment you trigger Ask, and excluded apps like 1Password are always skipped.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.label2)
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func ollamaModelPill(title: String, value: String) -> some View {
        let active = settings.askOllamaModel == value
        return Button {
            Feel.soft()
            settings.askOllamaModel = value
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(active ? .white : Theme.label2)
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(active ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.06))))
                .overlay(Capsule().strokeBorder(Color.white.opacity(active ? 0.25 : 0.08), lineWidth: 0.75))
        }
        .buttonStyle(PressableStyle())
    }

    private func refreshOllama() {
        checkingOllama = true
        let url = settings.askOllamaURL
        Task {
            let models = await AskService.fetchOllamaModels(baseURL: url)
            await MainActor.run {
                ollamaModels = models
                checkingOllama = false
            }
        }
    }

    // MARK: - Clipboard Tab

    private var clipboardTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("HISTORY")
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("History limit")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.label1)
                        Text("Pinned items never count toward your limit.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.label3)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(AppSettings.historyLimitOptions, id: \.self) { limit in
                            let selected = settings.historyLimit == limit
                            Button {
                                Feel.soft()
                                withAnimation(Theme.Motion.select) { settings.historyLimit = limit }
                            } label: {
                                Text(limit == 0 ? "∞" : "\(limit)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(selected ? .white : Theme.label2)
                                    .padding(.horizontal, 10).frame(height: 26)
                                    .background(
                                        Capsule().fill(selected ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.06)))
                                    )
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(16)

                cardDivider

                HStack {
                    HStack(spacing: 8) {
                        Text("\(clipboard.items.count)")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.accentTop)
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Capsule().fill(Theme.accent.opacity(0.18)))
                        Text("items currently kept")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.label2)
                    }
                    Spacer()
                    Button {
                        showClearConfirmation = true
                    } label: {
                        Text("Clear history…")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(clipboard.items.isEmpty ? Theme.label3 : Theme.danger)
                            .padding(.horizontal, 12).frame(height: 28)
                            .background(Capsule().fill(Theme.danger.opacity(clipboard.items.isEmpty ? 0.05 : 0.14)))
                            .overlay(Capsule().strokeBorder(Theme.danger.opacity(clipboard.items.isEmpty ? 0.1 : 0.35), lineWidth: 0.75))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(clipboard.items.isEmpty)
                }
                .padding(16)
            }
            .background(settingsCardBackground)

            HStack {
                sectionTitle("EXCLUDED APPS")
                Spacer()
                Menu {
                    let candidates = runningAppsAvailableToExclude()
                    if candidates.isEmpty {
                        Text("No other running apps")
                    } else {
                        ForEach(candidates, id: \.bundleID) { app in
                            Button(app.name) { addExcludedApp(app.bundleID) }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 10.5, weight: .bold))
                        Text("Add App").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.label1)
                    .padding(.horizontal, 10).frame(height: 25)
                    .background(Capsule().fill(Theme.cardGradient))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    Feel.soft()
                    settings.excludedBundleIDs = AppSettings.defaultExcludedApps
                    Self.logger.info("Reset excluded apps to defaults")
                } label: {
                    Text("Reset defaults")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(settings.excludedBundleIDs == AppSettings.defaultExcludedApps ? Theme.label3 : Theme.label2)
                }
                .buttonStyle(.plain)
                .disabled(settings.excludedBundleIDs == AppSettings.defaultExcludedApps)
            }

            VStack(spacing: 0) {
                if settings.excludedBundleIDs.isEmpty {
                    Text("No excluded apps. Passwords & concealed items are still never saved.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.label3)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(settings.excludedBundleIDs.enumerated()), id: \.element) { idx, bundleID in
                        if idx > 0 { cardDivider }
                        excludedAppRow(bundleID: bundleID)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                    }
                }
            }
            .background(settingsCardBackground)

            Text("Copies made in these apps — plus passwords and concealed pasteboard items — are never saved to Hold.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.label3)
                .padding(.horizontal, 4)
        }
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
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("MACOS PERMISSIONS")
            VStack(spacing: 0) {
                permissionRow(
                    title: "Accessibility",
                    detail: "Paste back, paste in order, window actions, and the hold gesture.",
                    granted: hasAccessibility
                ) {
                    if hasAccessibility {
                        Permissions.openAccessibilitySettings()
                    } else {
                        Permissions.requestAndOpenAccessibility()
                    }
                }
                cardDivider
                permissionRow(
                    title: "Screen Recording",
                    detail: "Live window previews, Grab OCR, Ask Your Screen, and window session snapshots.",
                    granted: hasScreenRecording
                ) {
                    if hasScreenRecording {
                        Permissions.openScreenRecordingSettings()
                    } else {
                        Permissions.requestAndOpenScreenRecording()
                    }
                }
            }
            .background(settingsCardBackground)

            sectionTitle("TROUBLESHOOTING")
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Permissions stuck?")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.label1)
                        Text("If a toggle is on in System Settings but Hold still asks, clear stale entries from older builds and ask again.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.label3)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Permissions.resetAndAskAgain()
                    } label: {
                        Text("Reset & Ask")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.label1)
                            .padding(.horizontal, 12).frame(height: 28)
                            .background(Capsule().fill(Theme.cardHoverGradient))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(16)

                if Permissions.isTranslocated {
                    cardDivider
                    HStack(spacing: 14) {
                        Text("Hold is running from Downloads, so macOS won't remember its permissions.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.warning)
                        Spacer(minLength: 8)
                        Button {
                            Permissions.moveToApplicationsAndRelaunch()
                        } label: {
                            Text("Move to Applications")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12).frame(height: 28)
                                .background(Capsule().fill(Theme.accentGradient))
                        }
                        .buttonStyle(PressableStyle())
                    }
                    .padding(16)
                }
            }
            .background(settingsCardBackground)

            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.success)
                Text("Clipboard, Grab, and Fit run 100% on your Mac. Ask only sends a frame when you explicitly ask a question (or stays offline in Local mode).")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.label2)
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Subviews & Helpers

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .bold))
            .tracking(1.0)
            .foregroundStyle(Theme.label3)
            .padding(.horizontal, 4)
    }

    private var settingsCardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Theme.cardFill)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.085), lineWidth: 1)
            )
    }

    private var cardDivider: some View {
        Rectangle().fill(Theme.separator).frame(height: 1).padding(.leading, 16)
    }

    private func toggleRow(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.label1)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.label3)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func triggerName(_ option: TriggerKeys) -> String {
        switch option {
        case .optionCommand: return "Option + Cmd"
        case .controlOption: return "Control + Opt"
        case .controlCommand: return "Control + Cmd"
        }
    }

    private func excludedAppRow(bundleID: String) -> some View {
        HStack(spacing: 10) {
            if let nsImage = AppIcons.icon(bundleID: bundleID) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 22, height: 22)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.label3)
                    .frame(width: 22, height: 22)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(displayName(for: bundleID))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                if displayName(for: bundleID) != bundleID {
                    Text(bundleID)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }
            }

            Spacer()

            IconActionButton(
                symbol: "minus",
                help: "Remove \(displayName(for: bundleID))",
                tint: Theme.label2,
                hoverFill: Theme.danger.opacity(0.85),
                size: 22
            ) {
                removeExcludedApp(bundleID)
            }
        }
    }

    private func permissionRow(
        title: String,
        detail: String,
        granted: Bool,
        openAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill((granted ? Theme.success : Theme.warning).opacity(0.18))
                    .frame(width: 34, height: 34)
                Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(granted ? Theme.success : Theme.warning)
            }
            .accessibilityLabel(granted ? "Granted" : "Not granted")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Text(granted ? "ON" : "NEEDED")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(granted ? Theme.success : Theme.warning)
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(Capsule().fill((granted ? Theme.success : Theme.warning).opacity(0.16)))
                }
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.label3)
            }

            Spacer(minLength: 8)

            Button(action: openAction) {
                Text(granted ? "Settings" : "Enable…")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(granted ? Theme.label2 : .white)
                    .padding(.horizontal, 13).frame(height: 28)
                    .background(Capsule().fill(granted ? AnyShapeStyle(Theme.cardGradient) : AnyShapeStyle(Theme.accentGradient)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(granted ? 0.12 : 0.25), lineWidth: 0.75))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(16)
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
            withAnimation(Theme.Motion.pop) { hasAccessibility = ax }
        }
        if sr != hasScreenRecording {
            withAnimation(Theme.Motion.pop) { hasScreenRecording = sr }
        }
    }
}
