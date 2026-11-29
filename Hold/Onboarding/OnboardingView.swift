// OWNER: Gemini task 3. Integrated by Claude unchanged.
import os
import SwiftUI

/// First-launch window: permissions + "hold ⌥⌘ now" tip. Hosted by Claude in a 560×620 window.
struct OnboardingView: View {
    @ObservedObject var events: GestureEvents
    @ObservedObject var settings: AppSettings
    var onFinish: () -> Void

    @State private var hasAccessibility = Permissions.hasAccessibility
    @State private var hasScreenRecording = Permissions.hasScreenRecording
    @State private var hasCompletedHold = false
    @State private var keysPressed = false
    @State private var appeared = false

    private static let logger = Logger(subsystem: "app.hold.Hold", category: "Onboarding")

    private var popAnimation: Animation {
        Theme.Motion.reduce ? .easeInOut(duration: 0.2) : Theme.Motion.pop
    }

    private var keyPressAnimation: Animation {
        Theme.Motion.reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.28, dampingFraction: 0.65)
    }

    var body: some View {
        VStack(spacing: 0) {
            heroSection
                .padding(.top, 28)

            permissionsSection
                .padding(.top, 26)

            tryItSection
                .padding(.top, 26)

            Spacer(minLength: 16)

            footerSection
                .padding(.bottom, 28)
        }
        .padding(.horizontal, 36)
        .frame(width: 560, height: 620)
        .background(Color.black)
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
            withAnimation(keyPressAnimation) {
                hasCompletedHold = true
                keysPressed = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(keyPressAnimation) {
                    keysPressed = false
                }
            }
        }
    }

    // MARK: - Sections

    private var heroSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.22))
                    .frame(width: 124, height: 124)
                    .blur(radius: 26)

                HoldMark()
                    .frame(width: 96, height: 96)
                    .shadow(color: Theme.accentBottom.opacity(0.35), radius: 18, y: 8)
            }
            .padding(.bottom, 2)

            Text("Welcome to Hold")
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(Theme.label1)

            Text("Everything you need, one hold away.")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Theme.label2)
        }
        .multilineTextAlignment(.center)
        .modifier(StaggerIn(index: 0, on: appeared))
    }

    private var permissionsSection: some View {
        VStack(spacing: 10) {
            permissionCard(
                title: "Accessibility",
                detail: "Paste back, paste in order, and the hold gesture.",
                granted: hasAccessibility
            ) {
                Permissions.promptAccessibility()
                Permissions.openAccessibilitySettings()
            }
            .modifier(StaggerIn(index: 1, on: appeared))

            permissionCard(
                title: "Screen Recording",
                detail: "Live thumbnails of your windows.",
                granted: hasScreenRecording
            ) {
                Permissions.requestScreenRecording()
            }
            .modifier(StaggerIn(index: 2, on: appeared))

            if Permissions.isTranslocated {
                Button { Permissions.moveToApplicationsAndRelaunch() } label: {
                    Label("Hold is running from Downloads, so macOS won't keep its permissions. Move to Applications",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.warning)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            } else if !hasAccessibility || !hasScreenRecording {
                Button { Permissions.resetAndAskAgain() } label: {
                    Text("Switched it on but it still says Allow? **Reset and ask again**")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.label2)
                }
                .buttonStyle(.plain)
                .help("Clears old entries for Hold left by earlier builds, then asks for permission again.")
                .padding(.top, 2)
            }

            Text("Hold works on your Mac only. Nothing you copy ever leaves it.")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Theme.label3)
                .padding(.top, 4)
                .modifier(StaggerIn(index: 3, on: appeared))
        }
    }

    private var tryItSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Capsule()
                    .fill(Theme.accent.opacity(hasCompletedHold ? 0.34 : 0))
                    .frame(width: 150, height: 56)
                    .blur(radius: 22)
                    .animation(Theme.Motion.reduce ? .easeInOut(duration: 0.2) : .easeOut(duration: 0.4), value: hasCompletedHold)

                HStack(spacing: 10) {
                    ForEach(settings.trigger.symbols, id: \.self) { symbol in
                        Keycap(label: symbol, size: 44)
                            .scaleEffect(keysPressed ? 0.92 : 1.0)
                    }
                }
            }

            Text(hasCompletedHold ? "That's Hold." : "Hold \(settings.trigger.label) anywhere")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(hasCompletedHold ? Theme.success : Theme.label2)
                .animation(.easeInOut(duration: 0.2), value: hasCompletedHold)
        }
        .modifier(StaggerIn(index: 4, on: appeared))
    }

    private var footerSection: some View {
        Button {
            settings.onboardingDone = true
            Self.logger.info("Onboarding completed")
            onFinish()
        } label: {
            Text("Start using Hold")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 28)
                .padding(.vertical, 11)
                .background(Capsule().fill(Theme.accentGradient))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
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
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(Theme.label2)
            }

            Spacer(minLength: 8)

            ZStack {
                if granted {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.success)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                        .accessibilityLabel("\(title) granted")
                } else {
                    Button(action: action) {
                        Text("Allow…")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.label1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Theme.tabFill)
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                }
            }
            .animation(popAnimation, value: granted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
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

/// 96 pt rounded violet square with top and bottom notches cut so the negative space forms an H.
private struct HoldMark: View {
    var body: some View {
        HoldMarkShape()
            .fill(Theme.accentGradient, style: FillStyle(eoFill: true))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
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
