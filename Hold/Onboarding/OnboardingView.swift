// OWNER: Gemini task 3. Polished to match Hold's obsidian + violet brand aesthetic.
import os
import SwiftUI

/// First-launch window: permissions + interactive "hold ⌥⌘ now" stage. Hosted in a 560×620 window.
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
    @State private var haloBreathe = false

    private static let logger = Logger(subsystem: "app.hold.Hold", category: "Onboarding")

    private var popAnimation: Animation {
        Theme.Motion.reduce ? .easeInOut(duration: 0.2) : Theme.Motion.pop
    }

    private var keyPressAnimation: Animation {
        Theme.Motion.reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.28, dampingFraction: 0.65)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.panelFill.ignoresSafeArea()
            RadialGradient(
                colors: [Theme.accent.opacity(haloBreathe ? 0.28 : 0.18), Theme.accent.opacity(0.04), .clear],
                center: .top,
                startRadius: 16,
                endRadius: 360
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                heroSection
                    .padding(.top, 30)

                permissionsSection
                    .padding(.top, 22)

                tryItSection
                    .padding(.top, 22)

                Spacer(minLength: 14)

                footerSection
                    .padding(.bottom, 28)
            }
            .padding(.horizontal, 36)
        }
        .frame(width: 560, height: 620)
        .onAppear {
            hasCompletedHold = events.holdCount > 0
            appeared = true
            if !Theme.Motion.reduce {
                withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                    haloBreathe = true
                }
            }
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
                withAnimation(.easeOut(duration: 0.7)) { ringBurst = true }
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
        VStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(haloBreathe ? 0.32 : 0.2))
                    .frame(width: 132, height: 132)
                    .blur(radius: 28)

                HoldMark()
                    .frame(width: 88, height: 88)
                    .shadow(color: Theme.accentBottom.opacity(0.45), radius: 22, y: 10)
            }
            .padding(.bottom, 2)

            HStack(spacing: 6) {
                Text("Welcome to")
                    .foregroundStyle(Theme.label1)
                Text("Hold")
                    .foregroundStyle(Theme.brandGradient)
            }
            .font(.system(size: 31, weight: .bold))
            .tracking(-0.8)

            Text("Your MacBook\u{2019}s notch, finally useful.")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(Theme.label2)

            HStack(spacing: 7) {
                featureChip("square.grid.2x2", "Windows")
                featureChip("doc.on.clipboard", "Clipboard")
                featureChip("text.viewfinder", "Grab")
                featureChip("square.stack.3d.down.right", "Sessions")
            }
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .modifier(StaggerIn(index: 0, on: appeared))
    }

    private func featureChip(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 4.5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.accentTop)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.label2)
        }
        .padding(.horizontal, 9).frame(height: 23)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.7))
    }

    private var permissionsSection: some View {
        VStack(spacing: 10) {
            permissionCard(
                title: "Accessibility",
                detail: "Paste back, paste in order, window actions, and the hold gesture.",
                granted: hasAccessibility
            ) {
                Permissions.promptAccessibility()
                Permissions.openAccessibilitySettings()
            }
            .modifier(StaggerIn(index: 1, on: appeared))

            permissionCard(
                title: "Screen Recording",
                detail: "Live window previews, Grab OCR, and window session snapshots.",
                granted: hasScreenRecording
            ) {
                Permissions.requestScreenRecording()
            }
            .modifier(StaggerIn(index: 2, on: appeared))

            if Permissions.isTranslocated {
                Button { Permissions.moveToApplicationsAndRelaunch() } label: {
                    Label("Hold is running from Downloads — Move to Applications so permissions stick",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.warning)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(PressableStyle())
                .padding(.top, 2)
            } else if !hasAccessibility || !hasScreenRecording {
                Button { Permissions.resetAndAskAgain() } label: {
                    Text("Switched it on but it still says Allow? **Reset and ask again**")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.label2)
                }
                .buttonStyle(PressableStyle())
                .help("Clears old entries for Hold left by earlier builds, then asks for permission again.")
                .padding(.top, 2)
            }

            Text("100% on-device. Nothing you copy ever leaves your Mac.")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(Theme.label3)
                .padding(.top, 2)
                .modifier(StaggerIn(index: 3, on: appeared))
        }
    }

    private var tryItSection: some View {
        VStack(spacing: 10) {
            ZStack {
                Capsule()
                    .fill((hasCompletedHold ? Theme.success : Theme.accent).opacity(hasCompletedHold ? 0.32 : 0.14))
                    .frame(width: 158, height: 58)
                    .blur(radius: 22)
                    .animation(Theme.Motion.reduce ? .easeInOut(duration: 0.2) : .easeOut(duration: 0.4), value: hasCompletedHold)

                Capsule()
                    .stroke(Theme.success.opacity(ringBurst ? 0 : (hasCompletedHold ? 0.85 : 0)), lineWidth: 2)
                    .frame(width: 114, height: 50)
                    .scaleEffect(ringBurst ? 1.65 : 0.9)

                HStack(spacing: 10) {
                    ForEach(settings.trigger.symbols, id: \.self) { symbol in
                        Keycap(label: symbol, size: 44, lit: keysPressed || hasCompletedHold)
                            .scaleEffect(keysPressed ? 0.91 : 1.0)
                    }
                }
            }

            HStack(spacing: 6) {
                if hasCompletedHold {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.success)
                        .transition(.scale.combined(with: .opacity))
                }
                Text(hasCompletedHold ? "Nice — that\u{2019}s Hold." : "Try holding \(settings.trigger.label) right now")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(hasCompletedHold ? Theme.success : Theme.label2)
            }
            .animation(.easeInOut(duration: 0.2), value: hasCompletedHold)
        }
        .modifier(StaggerIn(index: 4, on: appeared))
    }

    private var footerSection: some View {
        Button {
            Feel.engage()
            settings.onboardingDone = true
            Self.logger.info("Onboarding completed")
            onFinish()
        } label: {
            HStack(spacing: 8) {
                Text("Start using Hold")
                    .font(.system(size: 14.5, weight: .semibold))
                Image(systemName: "arrow.right")
                    .font(.system(size: 12.5, weight: .bold))
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 30)
            .padding(.vertical, 12)
            .background(Capsule().fill(Theme.accentGradient))
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
            )
            .shadow(color: Theme.accent.opacity(0.45), radius: 16, y: 6)
        }
        .buttonStyle(PressableStyle())
        .modifier(StaggerIn(index: 5, on: appeared))
    }

    // MARK: - Components

    private func permissionCard(
        title: String,
        detail: String,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.label1)

                Text(detail)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.label2)
            }

            Spacer(minLength: 8)

            ZStack {
                if granted {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Ready")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.success)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Capsule().fill(Theme.success.opacity(0.14)))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .accessibilityLabel("\(title) granted")
                } else {
                    Button(action: action) {
                        Text("Allow…")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 28)
                            .background(Capsule().fill(Theme.accentGradient))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                            .shadow(color: Theme.accent.opacity(0.35), radius: 8)
                    }
                    .buttonStyle(PressableStyle())
                    .transition(.opacity)
                }
            }
            .animation(popAnimation, value: granted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(granted ? Theme.success.opacity(0.06) : Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(granted ? Theme.success.opacity(0.32) : Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private func refreshPermissions() {
        let ax = Permissions.hasAccessibility
        let sr = Permissions.hasScreenRecording
        if ax != hasAccessibility {
            withAnimation(popAnimation) { hasAccessibility = ax }
        }
        if sr != hasScreenRecording {
            withAnimation(popAnimation) { hasScreenRecording = sr }
        }
    }
}

/// 88 pt rounded violet square with top and bottom notches cut so the negative space forms an H.
private struct HoldMark: View {
    var body: some View {
        HoldMarkShape()
            .fill(Theme.accentGradient, style: FillStyle(eoFill: true))
            .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(Theme.specularBorder, lineWidth: 1)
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
