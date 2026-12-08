import AppKit
import SwiftUI

/// Hold's Fit-inspired two-column Ask Your Screen view inside the notch panel:
/// Left column (`width: 288`): live captured screen hero card, privacy-aware context toggles,
/// and 2×2 app-aware 1-click quick action tiles.
/// Right column: streaming answer stage with 1-click Paste / Replace / Copy + instant prompt composer.
struct AskView: View {
    @EnvironmentObject var ask: AskController
    @EnvironmentObject var settings: AppSettings

    var onOpenSettings: () -> Void = {}

    @FocusState private var composerFocused: Bool
    @State private var hoverSend = false
    @State private var expandedPreview = false

    private var hasSelection: Bool {
        ask.includeSelection && (ask.context?.hasSelection ?? false)
    }

    var body: some View {
        ZStack {
            HStack(spacing: 14) {
                leftContextHero
                    .frame(width: 288)
                rightConversationStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.vertical, 14)
            .opacity(expandedPreview ? 0.18 : 1)
            .blur(radius: expandedPreview ? 6 : 0)
            .allowsHitTesting(!expandedPreview)

            if expandedPreview, let img = ask.previewImage {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(Theme.Motion.select) { expandedPreview = false } }

                VStack(spacing: 10) {
                    HStack {
                        Text(ask.context?.displayTitle ?? "Captured Screen")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.label1)
                            .lineLimit(1)
                        Spacer()
                        IconActionButton(symbol: "xmark", help: "Close preview", size: 24) {
                            withAnimation(Theme.Motion.select) { expandedPreview = false }
                        }
                    }
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        )
                }
                .padding(16)
                .frame(maxWidth: 660, maxHeight: 370)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Theme.surfaceElevated)
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.specularBorder, lineWidth: 1))
                        .shadow(color: .black.opacity(0.65), radius: 28, y: 12)
                )
                .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.select, value: expandedPreview)
        .onAppear {
            ask.ensureContextForTab()
            composerFocused = true
        }
        .onChange(of: ask.composerFocusToken) { _, _ in
            composerFocused = true
        }
    }

    // MARK: - Left Column: Context Hero Card (Matches Fit's Left Hero Card)

    private var leftContextHero: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header: active app icon + title + Retake / Clear buttons
            HStack(spacing: 9) {
                contextAppIcon
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(ask.context?.appName ?? "Your Screen")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(contextSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                IconActionButton(
                    symbol: "arrow.clockwise",
                    help: "Recapture active screen",
                    tint: Theme.label2,
                    size: 24
                ) {
                    ask.recaptureScreen()
                }
                if !ask.messages.isEmpty {
                    IconActionButton(
                        symbol: "square.and.pencil",
                        help: "New question",
                        tint: Theme.label2,
                        size: 24
                    ) {
                        ask.newThread()
                    }
                }
            }

            // Live Screen Capture Preview Box
            screenPreviewBox

            // Interactive Context Toggle Pills
            contextToggleRow

            // 2×2 App-Aware 1-Click Action Chips
            VStack(alignment: .leading, spacing: 7) {
                Text("QUICK ASK")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(Theme.label3)
                    .padding(.leading, 2)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)],
                    spacing: 7
                ) {
                    ForEach(ask.quickActions) { action in
                        AskQuickActionTile(action: action, disabled: ask.isStreaming) {
                            ask.send(action.prompt)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            // Subtle Backend Mode Indicator (clickable → Settings)
            Button(action: onOpenSettings) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(settings.askBackendMode == .localOllama ? Theme.success : Theme.accentTop)
                        .frame(width: 6, height: 6)
                        .shadow(color: (settings.askBackendMode == .localOllama ? Theme.success : Theme.accent).opacity(0.7), radius: 4)
                    Text(settings.askBackendMode.shortBadge)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.label2)
                    Spacer()
                    Text("Switch")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.label3)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.label3)
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7))
            }
            .buttonStyle(PressableStyle())
            .help("Choose Hold Cloud or Local Ollama in Settings")
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.05), Color.white.opacity(0.022)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    ask.isStreaming ? Theme.accent.opacity(0.55) : Color.white.opacity(0.085),
                    lineWidth: ask.isStreaming ? 1.4 : 1
                )
        )
        .animation(Theme.Motion.select, value: ask.isStreaming)
    }

    @ViewBuilder
    private var contextAppIcon: some View {
        if let icon = AppIcons.icon(bundleID: ask.context?.bundleID) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 30, height: 30)
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(Theme.accentGradient)
                Image(systemName: "sparkles")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)
        }
    }

    private var contextSubtitle: String {
        if ask.isCapturing { return "Capturing screen…" }
        if ask.context?.isExcludedApp == true { return "Protected app · screen skipped" }
        if let t = ask.context?.windowTitle, !t.isEmpty, t != ask.context?.appName {
            return t
        }
        return ask.context?.sourceLabel ?? "Ready to ask"
    }

    private var screenPreviewBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.black.opacity(0.45))

            if ask.isCapturing {
                Shimmer()
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).tint(Theme.accentTop)
                    Text("Capturing…")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.label2)
                }
            } else if ask.context?.isExcludedApp == true {
                VStack(spacing: 5) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.success)
                    Text("Private app protected")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Text("Screen wasn\u{2019}t captured")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.label3)
                }
            } else if let img = ask.previewImage {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(height: 108)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .opacity(ask.includeScreen ? 1 : 0.28)
                    .saturation(ask.includeScreen ? 1 : 0.2)
                    .overlay(alignment: .bottomLeading) {
                        LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text(ask.includeScreen ? "Tap to zoom" : "Hidden from Ask")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(.black.opacity(0.55)))
                            .padding(7)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .onTapGesture {
                        if ask.includeScreen {
                            withAnimation(Theme.Motion.select) { expandedPreview = true }
                        } else {
                            Feel.soft()
                            ask.includeScreen = true
                        }
                    }
            } else if !Permissions.hasScreenRecording {
                VStack(spacing: 6) {
                    Image(systemName: "rectangle.dashed.badge.record")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.warning)
                    Text("Enable Screen Recording to see your screen")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.label2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                    Button {
                        Permissions.requestAndOpenScreenRecording()
                    } label: {
                        Text("Allow…")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).frame(height: 22)
                            .background(Capsule().fill(Theme.accentGradient))
                    }
                    .buttonStyle(PressableStyle())
                }
            } else {
                VStack(spacing: 5) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 19))
                        .foregroundStyle(Theme.brandGradient)
                    Text("Text & question mode")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.label2)
                }
            }
        }
        .frame(height: 108)
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    ask.includeScreen && ask.previewImage != nil ? Theme.accentTop.opacity(0.32) : Color.white.opacity(0.08),
                    lineWidth: 1
                )
        )
    }

    private var contextToggleRow: some View {
        HStack(spacing: 6) {
            if ask.context?.hasImage == true && ask.context?.isExcludedApp == false {
                ContextPillToggle(
                    symbol: "macwindow",
                    title: "Screen",
                    isOn: $ask.includeScreen
                )
            }
            if let ctx = ask.context, ctx.hasSelection {
                ContextPillToggle(
                    symbol: "text.cursor",
                    title: "Selected · \(ctx.selectionWordCount)w",
                    isOn: $ask.includeSelection
                )
            }
            if ask.context?.hasClipboardText == true {
                ContextPillToggle(
                    symbol: "doc.on.clipboard",
                    title: "Clipboard",
                    isOn: $ask.includeClipboard
                )
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Right Column: Streaming Conversation & Composer

    private var rightConversationStage: some View {
        VStack(spacing: 10) {
            if ask.messages.isEmpty {
                emptyStage
            } else {
                messageThread
            }

            composerBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyStage: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 8)

            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.18))
                    .frame(width: 70, height: 70)
                    .blur(radius: 14)
                Circle()
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.24), Theme.accent.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 54, height: 54)
                    .overlay(Circle().strokeBorder(Theme.accentTop.opacity(0.42), lineWidth: 1))
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.brandGradient)
            }

            VStack(spacing: 5) {
                Text("Ask anything on your screen")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.label1)

                Text(emptySubtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.label2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            if let sel = ask.context?.selectedText, ask.includeSelection, !sel.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "text.quote")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.accentTop)
                        Text("SELECTED TEXT")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(Theme.label3)
                    }
                    Text(sel)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.label2)
                        .lineLimit(3)
                }
                .padding(12)
                .frame(maxWidth: 420, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.accent.opacity(0.24), lineWidth: 1))
            }

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white.opacity(0.025))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                )
        )
    }

    private var emptySubtitle: String {
        if let app = ask.context?.appName, ask.includeScreen, ask.previewImage != nil {
            return "Hold sees your \(app) window. Pick a quick action on the left or type any question below."
        }
        if hasSelection {
            return "Rewrite, explain, or polish your highlighted text — then press ⌘↩ to replace it in place."
        }
        return "Tap a quick action on the left, or ask anything below. Press \(settings.trigger.label)A from any app anytime."
    }

    private var messageThread: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(ask.messages) { msg in
                        if msg.role == .user {
                            HStack {
                                Spacer(minLength: 48)
                                Text(msg.text)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 9)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Theme.selectionGradient)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .strokeBorder(Theme.accentTop.opacity(0.32), lineWidth: 0.9)
                                            )
                                    )
                            }
                            .id(msg.id)
                        } else {
                            AskAssistantBubble(
                                message: msg,
                                copied: ask.copiedMessageID == msg.id,
                                replaceLabel: hasSelection ? "Replace" : "Paste",
                                onPaste: { ask.pasteIntoPreviousApp(msg.text) },
                                onCopy: { ask.copyText(msg.text, messageID: msg.id) },
                                onRetry: { ask.retryLast() },
                                onOpenSettings: onOpenSettings
                            )
                            .id(msg.id)
                        }
                    }
                    Color.clear.frame(height: 2).id("ask-bottom")
                }
                .padding(14)
            }
            .onChange(of: ask.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo("ask-bottom", anchor: .bottom) }
            }
            .onChange(of: ask.messages.last?.text.count ?? 0) { _, _ in
                proxy.scrollTo("ask-bottom", anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white.opacity(0.025))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.075), lineWidth: 1)
                )
        )
    }

    private var composerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ask.draft.isEmpty && !ask.isStreaming ? Theme.label3 : Theme.accentTop)

            TextField(
                "",
                text: $ask.draft,
                prompt: Text(ask.messages.isEmpty ? "Ask anything about this screen…" : "Ask a follow-up…")
                    .foregroundColor(Theme.label3)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.label1)
            .focused($composerFocused)
            .onSubmit {
                if !ask.isStreaming { ask.sendDraft() }
            }

            if ask.isStreaming {
                Button {
                    ask.stopStreaming()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text("Stop")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(Capsule().fill(Theme.danger.opacity(0.85)))
                }
                .buttonStyle(PressableStyle())
            } else {
                let canSend = !ask.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    ask.sendDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(canSend ? .white : Theme.label3)
                        .frame(width: 30, height: 30)
                        .background(
                            Circle().fill(
                                canSend
                                    ? AnyShapeStyle(Theme.accentGradient)
                                    : AnyShapeStyle(Color.white.opacity(0.07))
                            )
                        )
                        .shadow(color: Theme.accent.opacity(canSend && hoverSend ? 0.55 : 0), radius: 8)
                }
                .buttonStyle(PressableStyle())
                .disabled(!canSend)
                .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverSend = h } }
                .help("Send (↩)")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 46)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.045)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    composerFocused
                        ? AnyShapeStyle(LinearGradient(colors: [Theme.accentTop.opacity(0.75), Theme.accent.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(Color.white.opacity(0.10)),
                    lineWidth: composerFocused ? 1.3 : 1
                )
        )
    }
}

// MARK: - Subcomponents

private struct ContextPillToggle: View {
    let symbol: String
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            Feel.soft()
            withAnimation(Theme.Motion.select) { isOn.toggle() }
        } label: {
            HStack(spacing: 4.5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isOn ? .white : Theme.label3)
            .padding(.horizontal, 8.5)
            .frame(height: 23)
            .background(
                Capsule().fill(
                    isOn
                        ? AnyShapeStyle(Theme.accent.opacity(0.32))
                        : AnyShapeStyle(Color.white.opacity(0.05))
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    isOn ? Theme.accentTop.opacity(0.55) : Color.white.opacity(0.08),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(PressableStyle())
    }
}

private struct AskQuickActionTile: View {
    let action: AskQuickAction
    let disabled: Bool
    let onTap: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(hex: action.accentHex).opacity(0.22))
                    Image(systemName: action.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: action.accentHex))
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(action.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 46)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(hover ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Color.white.opacity(0.042)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(hover ? 0.2 : 0.08), lineWidth: 0.9)
            )
        }
        .buttonStyle(PressableStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

private struct AskAssistantBubble: View {
    let message: AskMessage
    let copied: Bool
    let replaceLabel: String
    let onPaste: () -> Void
    let onCopy: () -> Void
    let onRetry: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let err = message.error {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.warning)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(err)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.label1)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            AskActionChip(symbol: "arrow.clockwise", label: "Retry", prominent: true, action: onRetry)
                            AskActionChip(symbol: "gearshape", label: "Ask Settings", prominent: false, action: onOpenSettings)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.warning.opacity(0.1)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.warning.opacity(0.32), lineWidth: 1))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if message.text.isEmpty && message.isStreaming {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(Theme.accentTop)
                            Text("Thinking…")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.label2)
                        }
                        .padding(.vertical, 2)
                    } else {
                        AskFormattedText(text: message.text)
                            .textSelection(.enabled)

                        if message.isStreaming {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Theme.brandGradient)
                                    .frame(width: 6, height: 6)
                                Text("Streaming…")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(Theme.label3)
                            }
                            .padding(.top, 2)
                        }
                    }

                    if !message.isStreaming && !message.text.isEmpty {
                        HStack(spacing: 7) {
                            AskActionChip(
                                symbol: "arrow.turn.down.left",
                                label: replaceLabel,
                                keycap: "⌘↩",
                                prominent: true,
                                action: onPaste
                            )
                            AskActionChip(
                                symbol: copied ? "checkmark" : "doc.on.doc",
                                label: copied ? "Copied" : "Copy",
                                keycap: copied ? nil : "⌘C",
                                prominent: false,
                                successTint: copied,
                                action: onCopy
                            )
                            AskActionChip(
                                symbol: "arrow.clockwise",
                                label: "Retry",
                                prominent: false,
                                action: onRetry
                            )
                            Spacer()
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.085), lineWidth: 0.9)
                )
            }
        }
    }
}

/// Renders assistant answers with clean inline markdown and distinct fenced code blocks.
private struct AskFormattedText: View {
    let text: String

    private enum Block: Identifiable {
        case prose(id: Int, content: String)
        case code(id: Int, language: String?, content: String)

        var id: Int {
            switch self {
            case .prose(let id, _), .code(let id, _, _): return id
            }
        }
    }

    private var blocks: [Block] {
        var out: [Block] = []
        let lines = text.components(separatedBy: "\n")
        var inCode = false
        var codeLang: String?
        var buffer: [String] = []
        var nextID = 0

        func flush() {
            let joined = buffer.joined(separator: "\n")
            guard !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                buffer.removeAll()
                return
            }
            if inCode {
                out.append(.code(id: nextID, language: codeLang, content: joined))
            } else {
                out.append(.prose(id: nextID, content: joined))
            }
            nextID += 1
            buffer.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flush()
                if inCode {
                    inCode = false
                    codeLang = nil
                } else {
                    inCode = true
                    let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    codeLang = lang.isEmpty ? nil : lang
                }
            } else {
                buffer.append(line)
            }
        }
        flush()
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .prose(_, let content):
                    if let attr = try? AttributedString(
                        markdown: content,
                        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                    ) {
                        Text(attr)
                            .font(.system(size: 13.5))
                            .lineSpacing(3.5)
                            .foregroundStyle(Theme.label1)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(content)
                            .font(.system(size: 13.5))
                            .lineSpacing(3.5)
                            .foregroundStyle(Theme.label1)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                case .code(_, let lang, let content):
                    AskCodeBlock(language: lang, content: content)
                }
            }
        }
    }
}

private struct AskCodeBlock: View {
    let language: String?
    let content: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text((language ?? "code").uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.label3)
                Spacer()
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(content, forType: .string)
                    Feel.tick()
                    withAnimation(Theme.Motion.pop) { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        withAnimation(.easeOut(duration: 0.2)) { copied = false }
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(copied ? "Copied" : "Copy")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(copied ? Theme.success : Theme.label2)
                }
                .buttonStyle(.plain)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(content)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.accentTop)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8))
    }
}

private struct AskActionChip: View {
    let symbol: String
    let label: String
    var keycap: String? = nil
    var prominent: Bool = false
    var successTint: Bool = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                if let keycap {
                    Keycap(label: keycap, size: 15, lit: false)
                }
            }
            .foregroundStyle(prominent || successTint ? .white : Theme.label1)
            .padding(.leading, 10)
            .padding(.trailing, keycap == nil ? 10 : 5)
            .frame(height: 26)
            .background(
                Capsule().fill(
                    successTint
                        ? AnyShapeStyle(Theme.successGradient)
                        : (prominent
                            ? AnyShapeStyle(Theme.accentGradient)
                            : AnyShapeStyle(hover ? Theme.cardHoverGradient : Theme.cardGradient))
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    Color.white.opacity(prominent || successTint ? 0.25 : (hover ? 0.2 : 0.09)),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}
