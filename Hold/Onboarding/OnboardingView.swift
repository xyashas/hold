import os
import SwiftUI

/// First-launch setup window in Apple Setup Assistant / Pro hardware aesthetic.
/// Pure charcoal-black canvas, machined monochrome HoldMark, crisp grouped cards, pure-white CTAs.
struct OnboardingView: View {
    @ObservedObject var events: GestureEvents
    @ObservedObject var settings: AppSettings
    var onFinish: () -> Void

    @State private var hasAccessibility = Permissions.hasAccessibility
    @State private var hasScreenRecording = Permissions.hasScreenRecording
    @State private var hasCompletedHold = false
    @State private var keysPressed = false
    @State private var ringBurst = false
    @State private var appeared = false

    private static let logger = Logger(subsystem: "app.hold.Hold", category: "Onboarding")

    private var popAnimation: Animation {
        Theme.Motion.reduce ? .easeInOut(duration: 0.2) : Theme.Motion.pop
    }

    private var keyPressAnimation: Animation {
        Theme.Motion.reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.68)
    }

    private var readySteps: Int {
        (hasAccessibility ? 1 : 0) + (hasScreenRecording ? 1 : 0) + (hasCompletedHold ? 1 : 0)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.windowFill.ignoresSafeArea()

            VStack(spacing: 0) {
                heroSection
                    .padding(.top, 28)

                progressStrip
                    .padding(.top, 16)

                permissionsSection
                    .padding(.top, 14)

                tryItSection
                    .padding(.top, 18)

                Spacer(minLength: 10)

                footerSection
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 34)
        }
        .frame(width: 560, height: 660)
        .preferredColorScheme(.dark)
        .tint(.white)
        .onAppear {
            hasCompletedHold = events.holdCount > 0
            appeared = true
        }
        .task {
            refreshPermissions()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                refreshPermissions()
            }
        }
        .onChange(of: events.holdCount) { oldValue, newValue in
            guard newValue > oldValue else { return }
            Self.logger.info("User performed hold gesture during onboarding (count: \(newValue, privacy: .public))")
            Feel.engage()
            ringBurst = false
            withAnimation(keyPressAnimation) {
                hasCompletedHold = true
                keysPressed = true
            }
            if !Theme.Motion.reduce {
                withAnimation(.easeOut(duration: 0.65)) { ringBurst = true }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(180))
                withAnimation(keyPressAnimation) {
                    keysPressed = false
                }
            }
        }
    }

    // MARK: - Sections

    private var heroSection: some View {
        VStack(spacing: 10) {
            HoldMark()
                .frame(width: 72, height: 72)
                .shadow(color: .black.opacity(0.6), radius: 18, y: 8)
                .padding(.bottom, 2)

            Text("Welcome to Hold")
                .font(.system(size: 28, weight: .bold))
                .tracking(-0.7)
                .foregroundStyle(Theme.label1)

            Text("Your MacBook\u{2019}s notch, built like hardware.")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Theme.label2)

            HStack(spacing: 6) {
                featureChip("arrow.down.right.and.arrow.up.left", "Fit")
                featureChip("macwindow.on.rectangle", "Windows")
                featureChip("doc.on.clipboard", "Clipboard")
                featureChip("folder", "Files")
                featureChip("text.bubble", "Ask")
            }
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .modifier(StaggerIn(index: 0, on: appeared))
    }

    private var progressStrip: some View {
        HStack(spacing: 8) {
            stepDot(title: "Accessibility", done: hasAccessibility)
            stepConnector(active: hasAccessibility)
            stepDot(title: "Screen", done: hasScreenRecording)
            stepConnector(active: hasAccessibility && hasScreenRecording)
            stepDot(title: "Try \(settings.trigger.label)", done: hasCompletedHold)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6.5)
        .background(Capsule().fill(Theme.surface1))
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.7))
        .animation(popAnimation, value: readySteps)
        .modifier(StaggerIn(index: 1, on: appeared))
    }

    private func stepDot(title: String, done: Bool) -> some View {
        HStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(done ? Theme.success : Color.white.opacity(0.14))
                    .frame(width: 14, height: 14)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            Text(title)
                .font(.system(size: 11, weight: done ? .semibold : .medium))
                .foregroundStyle(done ? Theme.success : Theme.label3)
        }
    }

    private func stepConnector(active: Bool) -> some View {
        Capsule()
            .fill(active ? Theme.success.opacity(0.45) : Color.white.opacity(0.1))
            .frame(width: 18, height: 1.5)
    }

    private func featureChip(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 4.5) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Theme.label2)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.label2)
        }
        .padding(.horizontal, 8.5).frame(height: 23)
        .background(Capsule().fill(Theme.surface1))
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.65))
    }

    private var permissionsSection: some View {
        VStack(spacing: 8) {
            permissionCard(
                title: "Accessibility",
                detail: "Hold gesture (\(settings.trigger.label)), instant paste, paste-in-order, and window actions.",
                footnote: nil,
                granted: hasAccessibility
            ) {
                Permissions.requestAndOpenAccessibility()
            }
            .modifier(StaggerIn(index: 2, on: appeared))

            permissionCard(
                title: "Screen Recording",
                detail: "Live window previews, Grab OCR, Ask Your Screen, and session snapshots.",
                footnote: hasScreenRecording ? nil : "macOS may ask to reopen Hold after switching this on.",
                granted: hasScreenRecording
            ) {
                Permissions.requestAndOpenScreenRecording()
            }
            .modifier(StaggerIn(index: 3, on: appeared))

            if Permissions.isTranslocated {
                Button { Permissions.moveToApplicationsAndRelaunch() } label: {
                    Label("Hold is running from Downloads — Move to Applications so permissions stick",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.warning)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(PressableStyle())
                .padding(.top, 2)
            } else if !hasAccessibility || !hasScreenRecording {
                Button { Permissions.resetAndAskAgain() } label: {
                    Text("Switched it on but it still says Allow? **Reset and ask again**")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.label2)
                }
                .buttonStyle(PressableStyle())
                .help("Clears old entries for Hold left by earlier builds, then asks for permission again.")
                .padding(.top, 2)
            }

            Text("Clipboard, Grab, and Fit run 100% on-device. Ask only captures when you trigger it.")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(Theme.label3)
                .padding(.top, 1)
                .modifier(StaggerIn(index: 4, on: appeared))
        }
    }

    private var tryItSection: some View {
        let canTry = hasAccessibility
        return VStack(spacing: 9) {
            ZStack {
                Capsule()
                    .stroke(Theme.success.opacity(ringBurst ? 0 : (hasCompletedHold ? 0.8 : 0)), lineWidth: 1.75)
                    .frame(width: 110, height: 48)
                    .scaleEffect(ringBurst ? 1.55 : 0.92)

                HStack(spacing: 10) {
                    ForEach(settings.trigger.symbols, id: \.self) { symbol in
                        Keycap(label: symbol, size: 42, lit: keysPressed || hasCompletedHold)
                            .scaleEffect(keysPressed ? 0.92 : 1.0)
                    }
                }
                .opacity(canTry || hasCompletedHold ? 1 : 0.45)
            }

            HStack(spacing: 6) {
                if hasCompletedHold {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.success)
                        .transition(.scale.combined(with: .opacity))
                }
                Text(tryItPrompt)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hasCompletedHold ? Theme.success : (canTry ? Theme.label1 : Theme.label3))
            }
            .animation(.easeInOut(duration: 0.18), value: hasCompletedHold)
            .animation(.easeInOut(duration: 0.18), value: canTry)
        }
        .modifier(StaggerIn(index: 5, on: appeared))
    }

    private var tryItPrompt: String {
        if hasCompletedHold { return "Nice — that\u{2019}s Hold." }
        if !hasAccessibility { return "Grant Accessibility above to test \(settings.trigger.label)" }
        return "Try holding \(settings.trigger.label) right now"
    }

    private var footerSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "power.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(settings.launchAtLogin ? Theme.label1 : Theme.label3)
                Text("Launch Hold automatically at login")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.label2)
                Spacer()
                Toggle("", isOn: $settings.launchAtLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface1))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))

            Button {
                Feel.engage()
                settings.onboardingDone = true
                Self.logger.info("Onboarding completed")
                onFinish()
            } label: {
                HStack(spacing: 7) {
                    Text(hasAccessibility && hasScreenRecording ? "Start using Hold" : "Continue to Hold")
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(Theme.primaryLabel)
                .padding(.horizontal, 30)
                .padding(.vertical, 11)
                .background(Capsule().fill(Theme.primaryFill))
            }
            .buttonStyle(PressableStyle())
        }
        .modifier(StaggerIn(index: 6, on: appeared))
    }

    // MARK: - Components

    private func permissionCard(
        title: String,
        detail: String,
        footnote: String?,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)

                Text(detail)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(Theme.label2)
                    .fixedSize(horizontal: false, vertical: true)

                if let footnote {
                    Text(footnote)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.label3)
                        .padding(.top, 1)
                }
            }

            Spacer(minLength: 8)

            ZStack {
                if granted {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Ready")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.success)
                    .padding(.horizontal, 10).frame(height: 27)
                    .background(Capsule().fill(Theme.success.opacity(0.14)))
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                    .accessibilityLabel("\(title) granted")
                } else {
                    Button(action: action) {
                        Text("Allow…")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.primaryLabel)
                            .padding(.horizontal, 14)
                            .frame(height: 27)
                            .background(Capsule().fill(Theme.primaryFill))
                    }
                    .buttonStyle(PressableStyle())
                    .transition(.opacity)
                }
            }
            .animation(popAnimation, value: granted)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(granted ? Theme.success.opacity(0.06) : Theme.surface1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(granted ? Theme.success.opacity(0.30) : Theme.hairline, lineWidth: 0.75)
        )
    }

    private func refreshPermissions() {
        let ax = Permissions.hasAccessibility
        let sr = Permissions.hasScreenRecording
        if ax != hasAccessibility {
            if ax { Feel.tick() }
            withAnimation(popAnimation) { hasAccessibility = ax }
        }
        if sr != hasScreenRecording {
            if sr { Feel.tick() }
            withAnimation(popAnimation) { hasScreenRecording = sr }
        }
    }
}

/// Sculpted anodized titanium/obsidian Hold hardware mark with negative-space notch H.
private struct HoldMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x262629), Color(hex: 0x0A0A0C)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            HoldMarkShape()
                .fill(
                    LinearGradient(
                        colors: [Color.white, Color(hex: 0xC8C8CE)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    style: FillStyle(eoFill: true)
                )
                .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(Theme.specularBorder, lineWidth: 0.9)
        )
    }
}

private struct HoldMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cornerRadius = rect.width * 0.23
        path.addRoundedRect(
            in: rect,
            cornerSize: CGSize(width: cornerRadius, height: cornerRadius),
            style: .continuous
        )

        let notchWidth = rect.width * 0.34
        let notchDepth = rect.height * 0.34
        let notchCorner = rect.width * 0.105
        let notchX = rect.midX - notchWidth / 2

        let topNotch = CGRect(
            x: notchX,
            y: rect.minY - notchCorner,
            width: notchWidth,
            height: notchDepth + notchCorner
        )
        path.addRoundedRect(
            in: topNotch,
            cornerSize: CGSize(width: notchCorner, height: notchCorner),
            style: .continuous
        )

        let bottomNotch = CGRect(
            x: notchX,
            y: rect.maxY - notchDepth,
            width: notchWidth,
            height: notchDepth + notchCorner
        )
        path.addRoundedRect(
            in: bottomNotch,
            cornerSize: CGSize(width: notchCorner, height: notchCorner),
            style: .continuous
        )

        return path
    }
}
