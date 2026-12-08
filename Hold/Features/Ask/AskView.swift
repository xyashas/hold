import AppKit
import SwiftUI

/// Hold's Cupertino-monochrome two-column Ask Your Screen view inside the notch:
/// Left column (`width: 268`): live captured screen preview, pure-white toggle pills,
/// and monochrome 2×2 quick actions.
/// Right column: calm streaming answer surface with crisp pure-white Paste/Replace CTA and Send orb.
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
            HStack(spacing: 12) {
                leftContextHero
                    .frame(width: 268)
                rightConversationStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.vertical, 12)
            .opacity(expandedPreview ? 0.16 : 1)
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
                        IconActionButton(symbol: "xmark", help: "Close preview", size: 22) {
                            withAnimation(Theme.Motion.select) { expandedPreview = false }
                        }
                    }
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Theme.hairlineHover, lineWidth: 0.75)
                        )
                }
                .padding(15)
                .frame(maxWidth: 620, maxHeight: 350)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.surfaceElevated)
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.hairlineHover, lineWidth: 0.75))
                        .shadow(color: .black.opacity(0.68), radius: 28, y: 12)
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

    // MARK: - Left Column: Context Hero Card

    private var leftContextHero: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                contextAppIcon
                VStack(alignment: .leading, spacing: 1) {
                    Text(ask.context?.appName ?? "Your Screen")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(contextSubtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                IconActionButton(
                    symbol: "arrow.clockwise",
                    help: "Recapture active screen",
                    tint: Theme.label2,
                    size: 22
                ) {
                    ask.recaptureScreen()
                }
                if !ask.messages.isEmpty {
                    IconActionButton(
                        symbol: "square.and.pencil",
                        help: "New question",
                        tint: Theme.label2,
                        size: 22
                    ) {
                        ask.newThread()
                    }
                }
            }

            screenPreviewBox
            contextToggleRow

            VStack(alignment: .leading, spacing: 6) {
                Text("QUICK ASK")
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.label3)
                    .padding(.leading, 2)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                    spacing: 6
                ) {
                    ForEach(ask.quickActions) { action in
                        AskQuickActionTile(action: action, disabled: ask.isStreaming) {
                            ask.send(action.prompt)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            Button(action: onOpenSettings) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(settings.askBackendMode == .localOllama ? Theme.success : Color.white.opacity(0.75))
                        .frame(width: 5.5, height: 5.5)
                    Text(settings.askBackendMode.shortBadge)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.label2)
                    Spacer()
                    Text("Switch")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.label3)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Theme.label3)
                }
                .padding(.horizontal, 9)
                .frame(height: 25)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.42)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
            }
            .buttonStyle(PressableStyle())
            .help("Choose Hold Cloud or Local Ollama in Settings")
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.surface1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    ask.isStreaming ? Color.white.opacity(0.32) : Theme.hairline,
                    lineWidth: ask.isStreaming ? 1 : 0.75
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
                .frame(width: 26, height: 26)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(Theme.surface2)
                    .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
                Image(systemName: "macwindow")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.label1)
            }
            .frame(width: 26, height: 26)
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
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.black.opacity(0.55))

            if ask.isCapturing {
                Shimmer()
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Capturing…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.label2)
                }
            } else if ask.context?.isExcludedApp == true {
                VStack(spacing: 4) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.success)
                    Text("Private app protected")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Text("Screen wasn\u{2019}t captured")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.label3)
                }
            } else if let img = ask.previewImage {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(height: 98)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .opacity(ask.includeScreen ? 1 : 0.25)
                    .saturation(ask.includeScreen ? 1 : 0.15)
                    .overlay(alignment: .bottomLeading) {
                        LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text(ask.includeScreen ? "Zoom" : "Hidden")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Capsule().fill(.black.opacity(0.72)))
                            .padding(6)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .onTapGesture {
                        if ask.includeScreen {
                            withAnimation(Theme.Motion.select) { expandedPreview = true }
                        } else {
                            Feel.soft()
                            ask.includeScreen = true
                        }
                    }
            } else if !Permissions.hasScreenRecording {
                VStack(spacing: 5) {
                    Image(systemName: "rectangle.dashed.badge.record")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.warning)
                    Text("Enable Screen Recording to see your screen")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.label2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                    Button {
                        Permissions.requestAndOpenScreenRecording()
                    } label: {
                        Text("Allow…")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.primaryLabel)
                            .padding(.horizontal, 10).frame(height: 21)
                            .background(Capsule().fill(Theme.primaryFill))
                    }
                    .buttonStyle(PressableStyle())
                }
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.label2)
                    Text("Text & question mode")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.label2)
                }
            }
        }
        .frame(height: 98)
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.7)
        )
    }

    private var contextToggleRow: some View {
        HStack(spacing: 5) {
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
        VStack(spacing: 9) {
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
        VStack(spacing: 12) {
            Spacer(minLength: 6)

            ZStack {
                Circle()
                    .fill(Theme.surface2)
                    .frame(width: 46, height: 46)
                    .overlay(Circle().strokeBorder(Theme.hairlineHover, lineWidth: 0.7))
                Image(systemName: "text.bubble")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.label1)
            }

            VStack(spacing: 4) {
                Text("Ask anything on your screen")
                    .font(.system(size: 16.5, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.label1)

                Text(emptySubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.label2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }

            if let sel = ask.context?.selectedText, ask.includeSelection, !sel.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4.5) {
                        Image(systemName: "text.quote")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.label2)
                        Text("SELECTED TEXT")
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Theme.label3)
                    }
                    Text(sel)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.label2)
                        .lineLimit(3)
                }
                .padding(11)
                .frame(maxWidth: 400, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.surface1))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
            }

            Spacer(minLength: 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: 0x0B0B0D))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.7)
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
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(ask.messages) { msg in
                        if msg.role == .user {
                            HStack {
                                Spacer(minLength: 44)
                                Text(msg.text)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Theme.label1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .fill(Theme.surface2)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                    .strokeBorder(Theme.hairlineHover, lineWidth: 0.65)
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
                .padding(12)
            }
            .onChange(of: ask.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo("ask-bottom", anchor: .bottom) }
            }
            .onChange(of: ask.messages.last?.text.count ?? 0) { _, _ in
                proxy.scrollTo("ask-bottom", anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: 0x0B0B0D))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.7)
                )
        )
    }

    private var composerBar: some View {
        HStack(spacing: 9) {
            TextField(
                "",
                text: $ask.draft,
                prompt: Text(ask.messages.isEmpty ? "Ask anything about this screen…" : "Ask a follow-up…")
                    .foregroundColor(Theme.label3)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5, weight: .regular))
            .foregroundStyle(Theme.label1)
            .focused($composerFocused)
            .onSubmit {
                if !ask.isStreaming { ask.sendDraft() }
            }

            if ask.isStreaming {
                Button {
                    ask.stopStreaming()
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("Stop")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(Theme.danger))
                }
                .buttonStyle(PressableStyle())
            } else {
                let canSend = !ask.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    ask.sendDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(canSend ? Theme.primaryLabel : Theme.label3)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle().fill(canSend ? Theme.primaryFill : Theme.surface2)
                        )
                }
                .buttonStyle(PressableStyle())
                .disabled(!canSend)
                .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hoverSend = h } }
                .help("Send (↩)")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(height: 42)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Theme.surface1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    composerFocused ? Color.white.opacity(0.34) : Theme.hairline,
                    lineWidth: composerFocused ? 1 : 0.75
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
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isOn ? Theme.primaryLabel : Theme.label3)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(isOn ? Theme.primaryFill : Theme.surface2))
            .overlay(Capsule().strokeBorder(isOn ? Color.white : Theme.hairline, lineWidth: 0.6))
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
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(hover ? Theme.primaryFill : Theme.surface2)
                    Image(systemName: action.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hover ? Theme.primaryLabel : Theme.label1)
                }
                .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(action.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(height: 42)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hover ? Theme.surface2 : Color.black.opacity(0.38))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(hover ? Theme.hairlineHover : Theme.hairline, lineWidth: 0.65)
            )
        }
        .buttonStyle(PressableStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hover = h } }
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
        VStack(alignment: .leading, spacing: 9) {
            if let err = message.error {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.warning)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(err)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.label1)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 7) {
                            AskActionChip(symbol: "arrow.clockwise", label: "Retry", prominent: true, action: onRetry)
                            AskActionChip(symbol: "gearshape", label: "Ask Settings", prominent: false, action: onOpenSettings)
                        }
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.warning.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.warning.opacity(0.28), lineWidth: 0.75))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if message.text.isEmpty && message.isStreaming {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.small)
                            Text("Thinking…")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.label2)
                        }
                        .padding(.vertical, 2)
                    } else {
                        AskFormattedText(text: message.text)
                            .textSelection(.enabled)

                        if message.isStreaming {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color.white.opacity(0.75))
                                    .frame(width: 5, height: 5)
                                Text("Streaming…")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Theme.label3)
                            }
                            .padding(.top, 2)
                        }
                    }

                    if !message.isStreaming && !message.text.isEmpty {
                        HStack(spacing: 6) {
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
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Theme.surface1)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.7)
                )
            }
        }
    }
}

/// Renders assistant answers with clean inline markdown and crisp monochrome code blocks.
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
                            .font(.system(size: 13))
                            .lineSpacing(3.5)
                            .foregroundStyle(Theme.label1)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(content)
                            .font(.system(size: 13))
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
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text((language ?? "code").uppercased())
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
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
                            .font(.system(size: 9, weight: .semibold))
                        Text(copied ? "Copied" : "Copy")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(copied ? Theme.success : Theme.label2)
                }
                .buttonStyle(.plain)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(content)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.65))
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
                    .font(.system(size: 9.5, weight: .bold))
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                if let keycap {
                    Keycap(label: keycap, size: 14.5, lit: false, inverted: prominent && !successTint)
                }
            }
            .foregroundStyle(successTint ? Color.white : (prominent ? Theme.primaryLabel : Theme.label1))
            .padding(.leading, 9.5)
            .padding(.trailing, keycap == nil ? 9.5 : 5)
            .frame(height: 25)
            .background(
                Capsule().fill(
                    successTint
                        ? Theme.success
                        : (prominent ? Theme.primaryFill : (hover ? Theme.surface3 : Theme.surface2))
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    successTint
                        ? Theme.success
                        : (prominent ? Color.white : (hover ? Theme.hairlineHover : Theme.hairline)),
                    lineWidth: 0.6
                )
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hover = h } }
    }
}
