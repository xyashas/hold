import CoreGraphics
import Foundation

/// How Hold answers Ask Your Screen questions.
enum AskBackendMode: String, CaseIterable, Identifiable, Codable {
    /// Zero-setup Hold Cloud proxy (Gemini 2.5 Flash). Works immediately with no API key.
    case cloud
    /// 100% offline local Ollama server running on this Mac.
    case localOllama

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cloud: return "Hold Cloud"
        case .localOllama: return "Local Only (Ollama)"
        }
    }

    var shortBadge: String {
        switch self {
        case .cloud: return "Hold Cloud"
        case .localOllama: return "Local · Ollama"
        }
    }

    var subtitle: String {
        switch self {
        case .cloud: return "Ready out of the box. Powered by Gemini vision — no API key needed."
        case .localOllama: return "100% offline using your local Ollama server. Nothing leaves your Mac."
        }
    }
}

/// Snapshot of what the user is looking at when Ask is triggered.
struct AskContext: Equatable, Sendable {
    var appName: String?
    var bundleID: String?
    var windowTitle: String?
    var selectedText: String?
    var clipboardText: String?
    /// Resized JPEG representation of the captured window/screen (nil if excluded or unavailable).
    var imageJPEGData: Data?
    /// Pixel dimensions of the JPEG image for subtle metadata display.
    var imageSize: CGSize?
    /// True when the active app is in the user's excluded privacy list (e.g. 1Password).
    var isExcludedApp: Bool = false
    /// Human-readable source badge (e.g. "Active window", "Clipboard image", "Dropped file").
    var sourceLabel: String = "Active window"
    var capturedAt: Date = Date()

    var hasImage: Bool { !(imageJPEGData?.isEmpty ?? true) }
    var hasSelection: Bool { !(selectedText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
    var hasClipboardText: Bool { !(clipboardText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }

    var displayTitle: String {
        if let t = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return t
        }
        if let a = appName?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
            return a
        }
        return sourceLabel
    }

    var selectionWordCount: Int {
        guard let s = selectedText else { return 0 }
        return s.split(whereSeparator: \.isWhitespace).count
    }

    /// Trims oversized text payloads cleanly before sending over the network.
    func sanitized(includeImage: Bool, includeSelection: Bool, includeClipboard: Bool, maxChars: Int = 12_000) -> AskPayloadContext {
        let sel: String? = includeSelection ? Self.clamp(selectedText, maxChars: maxChars) : nil
        let clip: String? = includeClipboard ? Self.clamp(clipboardText, maxChars: maxChars) : nil
        let img: Data? = (includeImage && !isExcludedApp) ? imageJPEGData : nil
        return AskPayloadContext(
            appName: appName,
            windowTitle: windowTitle,
            selectedText: sel,
            clipboardText: clip,
            imageJPEGData: img
        )
    }

    static func clamp(_ text: String?, maxChars: Int) -> String? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.count <= maxChars { return raw }
        return String(raw.prefix(maxChars)) + "\n…[truncated]"
    }
}

/// Wire-ready sanitized context sent to the backend.
struct AskPayloadContext: Equatable, Sendable {
    var appName: String?
    var windowTitle: String?
    var selectedText: String?
    var clipboardText: String?
    var imageJPEGData: Data?
}

/// One turn in an Ask conversation thread.
struct AskMessage: Identifiable, Equatable, Sendable {
    enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    var id = UUID()
    var role: Role
    var text: String
    var createdAt = Date()
    var isStreaming = false
    var error: String?
}

/// A 1-click app-aware prompt chip rendered inside the Ask left hero card.
struct AskQuickAction: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let prompt: String
    let accentHex: UInt32
}

/// Pure, app-aware prompt suggestions and privacy checks.
enum AskPrompts {
    static let defaultEndpoint = "https://hold-vercel-ask.vercel.app/api/ask"
    static let defaultOllamaURL = "http://127.0.0.1:11434"

    static let systemPrompt = """
    You are Hold Ask, a fast, sharp assistant built into the MacBook notch.
    The user is asking about what is currently on their screen, their selected text, or their clipboard.
    Rules:
    - Start immediately with the answer. No filler ("Sure!", "Here's...", "Based on the screenshot...").
    - Be concise, accurate, and easy to scan (short paragraphs, crisp bullets, or clean code blocks).
    - If asked to draft a reply, rewrite text, or fix grammar, return ONLY the ready-to-paste text unless explanation is requested.
    - When debugging an error or code on screen, identify the root cause in one sentence and give the exact fix.
    - If something in the screenshot is too blurry or cropped to read reliably, say so briefly instead of guessing.
    """

    /// Returns 4 tailored 1-click actions matching the active app, browser tab title, and available context.
    static func quickActions(
        bundleID: String?,
        appName: String?,
        windowTitle: String? = nil,
        hasSelection: Bool,
        hasImage: Bool
    ) -> [AskQuickAction] {
        // When the user highlighted text before hitting Ask, prioritize instant text transforms.
        if hasSelection {
            return [
                AskQuickAction(
                    id: "sel-rewrite",
                    title: "Rewrite cleanly",
                    subtitle: "Tighter & clearer",
                    symbol: "wand.and.stars",
                    prompt: "Rewrite the selected text so it is clearer, tighter, and natural. Return only the rewritten text.",
                    accentHex: 0x7C6CFF
                ),
                AskQuickAction(
                    id: "sel-explain",
                    title: "Explain simply",
                    subtitle: "Plain English",
                    symbol: "lightbulb.fill",
                    prompt: "Explain the selected text in simple, clear terms.",
                    accentHex: 0x38BDF8
                ),
                AskQuickAction(
                    id: "sel-fix",
                    title: "Fix & polish",
                    subtitle: "Grammar & tone",
                    symbol: "checkmark.seal.fill",
                    prompt: "Fix any grammar, spelling, or awkward phrasing in the selected text while keeping my tone. Return only the corrected text.",
                    accentHex: 0x34C759
                ),
                AskQuickAction(
                    id: "sel-bullets",
                    title: "Key bullets",
                    subtitle: "Scannable summary",
                    symbol: "list.bullet.rectangle",
                    prompt: "Turn the selected text into concise, scannable bullet points.",
                    accentHex: 0xF59E0B
                ),
            ]
        }

        let id = (bundleID ?? "").lowercased()
        let name = (appName ?? "").lowercased()
        let title = (windowTitle ?? "").lowercased()

        if isCodingApp(bundleID: id, appName: name, windowTitle: title) {
            return [
                AskQuickAction(
                    id: "code-error",
                    title: "Explain error",
                    subtitle: "Root cause & fix",
                    symbol: "exclamationmark.triangle.fill",
                    prompt: "Explain the error or issue visible on my screen and give the exact fix.",
                    accentHex: 0xFF6B6B
                ),
                AskQuickAction(
                    id: "code-explain",
                    title: "Explain code",
                    subtitle: "What this does",
                    symbol: "chevron.left.forwardslash.chevron.right",
                    prompt: "Explain what the code visible on my screen does, step by step, concisely.",
                    accentHex: 0x7C6CFF
                ),
                AskQuickAction(
                    id: "code-review",
                    title: "Spot bugs",
                    subtitle: "Edge cases & fixes",
                    symbol: "ant.fill",
                    prompt: "Review the code on screen for bugs, edge cases, or performance issues and suggest clean improvements.",
                    accentHex: 0xF59E0B
                ),
                AskQuickAction(
                    id: "code-command",
                    title: "Next command",
                    subtitle: "Exact fix to run",
                    symbol: "terminal.fill",
                    prompt: "Based on my terminal or editor output on screen, give me the exact next command or snippet to fix or continue.",
                    accentHex: 0x34C759
                ),
            ]
        }

        if isMessagingApp(bundleID: id, appName: name, windowTitle: title) {
            return [
                AskQuickAction(
                    id: "msg-reply",
                    title: "Draft reply",
                    subtitle: "Ready to send",
                    symbol: "arrowshape.turn.up.left.fill",
                    prompt: "Read the message thread on my screen and draft a clear, natural, concise reply. Return only the reply text.",
                    accentHex: 0x7C6CFF
                ),
                AskQuickAction(
                    id: "msg-summary",
                    title: "Summarize",
                    subtitle: "TL;DR of thread",
                    symbol: "text.alignleft",
                    prompt: "Summarize the conversation on my screen in 3-5 concise bullets.",
                    accentHex: 0x38BDF8
                ),
                AskQuickAction(
                    id: "msg-actions",
                    title: "Action items",
                    subtitle: "Tasks & owners",
                    symbol: "checklist",
                    prompt: "Extract all action items, questions waiting on me, and deadlines from the thread on screen.",
                    accentHex: 0x34C759
                ),
                AskQuickAction(
                    id: "msg-polite",
                    title: "Decline kindly",
                    subtitle: "Warm & brief",
                    symbol: "hand.wave.fill",
                    prompt: "Draft a warm, polite, brief reply declining or pushing back on the latest request on screen. Return only the reply.",
                    accentHex: 0xF59E0B
                ),
            ]
        }

        if isDesignApp(bundleID: id, appName: name, windowTitle: title) {
            return [
                AskQuickAction(
                    id: "design-critique",
                    title: "Critique UI",
                    subtitle: "Hierarchy & polish",
                    symbol: "sparkles",
                    prompt: "Give a sharp, practical design critique of the UI on screen: hierarchy, spacing, contrast, and top 3 improvements.",
                    accentHex: 0xD946EF
                ),
                AskQuickAction(
                    id: "design-copy",
                    title: "Sharper copy",
                    subtitle: "Headlines & CTAs",
                    symbol: "textformat.alt",
                    prompt: "Suggest cleaner, punchier copy for the headlines, labels, and buttons visible in this design.",
                    accentHex: 0x7C6CFF
                ),
                AskQuickAction(
                    id: "design-a11y",
                    title: "Check contrast",
                    subtitle: "Readability audit",
                    symbol: "eye.fill",
                    prompt: "Audit the visible design for text readability, visual contrast, and usability issues.",
                    accentHex: 0x34C759
                ),
                AskQuickAction(
                    id: "design-spec",
                    title: "SwiftUI / CSS",
                    subtitle: "Layout breakdown",
                    symbol: "square.on.square.dashed",
                    prompt: "Break down the layout structure, colors, and component hierarchy of the UI on screen so I can implement it cleanly.",
                    accentHex: 0x38BDF8
                ),
            ]
        }

        // General / Browser / PDF / Notes
        return [
            AskQuickAction(
                id: "gen-summarize",
                title: "Summarize",
                subtitle: hasImage ? "Key takeaways" : "Quick overview",
                symbol: "text.alignleft",
                prompt: "Summarize what is on my screen into crisp, high-signal bullet points.",
                accentHex: 0x7C6CFF
            ),
            AskQuickAction(
                id: "gen-explain",
                title: "Explain this",
                subtitle: "Simple breakdown",
                symbol: "lightbulb.fill",
                prompt: "Explain what I'm looking at on screen clearly and concisely.",
                accentHex: 0x38BDF8
            ),
            AskQuickAction(
                id: "gen-extract",
                title: "Extract data",
                subtitle: "Tables & numbers",
                symbol: "tablecells",
                prompt: "Extract the key facts, numbers, dates, or table data visible on my screen in clean structured format.",
                accentHex: 0x34C759
            ),
            AskQuickAction(
                id: "gen-reply",
                title: "Draft response",
                subtitle: "Ready to paste",
                symbol: "paperplane.fill",
                prompt: "Based on what's on my screen, draft a concise, well-written response I can paste right away.",
                accentHex: 0xF59E0B
            ),
        ]
    }

    static func isCodingApp(bundleID: String, appName: String, windowTitle: String = "") -> Bool {
        let codeTokens = [
            "xcode", "vscode", "visual studio", "cursor", "zed", "terminal",
            "iterm", "ghostty", "warp", "jetbrains", "intellij", "pycharm",
            "webstorm", "sublime", "neovim", "windsurf", "nova", "alacritty",
        ]
        if codeTokens.contains(where: { bundleID.contains($0) || appName.contains($0) }) {
            return true
        }
        let webCodeTokens = [
            "terminal", "bash", "shell", "console", "github", "gitlab", "stack overflow",
            "stackoverflow", "replit", "codesandbox", "codepen", "leetcode", "hackerrank",
            "jupyter", "colab", "playground", "compiler", "gdb", "ide", "localhost:",
            "vercel", "supabase", "cloudflare", "aws console",
        ]
        return webCodeTokens.contains { windowTitle.contains($0) }
    }

    static func isMessagingApp(bundleID: String, appName: String, windowTitle: String = "") -> Bool {
        let msgTokens = [
            "mail", "slack", "discord", "messages", "whatsapp", "telegram",
            "signal", "spark", "mimestream", "superhuman", "outlook", "teams", "linear",
        ]
        if msgTokens.contains(where: { bundleID.contains($0) || appName.contains($0) }) {
            return true
        }
        let webMsgTokens = [
            "gmail", "inbox", "slack", "discord", "whatsapp", "telegram",
            "outlook", "messenger", "direct messages", "mail -", "— mail",
        ]
        return webMsgTokens.contains { windowTitle.contains($0) }
    }

    static func isDesignApp(bundleID: String, appName: String, windowTitle: String = "") -> Bool {
        let designTokens = [
            "figma", "sketch", "framer", "keynote", "illustrator", "photoshop", "canva", "pixelmator",
        ]
        if designTokens.contains(where: { bundleID.contains($0) || appName.contains($0) }) {
            return true
        }
        let webDesignTokens = ["figma", "canva", "framer", "miro", "excalidraw", "dribbble"]
        return webDesignTokens.contains { windowTitle.contains($0) }
    }

    /// Detects whether a global search query looks like a natural question meant for Ask.
    static func looksLikeQuestion(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 4 else { return false }
        if q.hasSuffix("?") { return true }
        let lower = q.lowercased()
        let starters = [
            "ask ", "why ", "how ", "what ", "explain ", "summarize ", "fix ", "draft ", "rewrite ", "translate ",
        ]
        return starters.contains { lower.hasPrefix($0) }
    }
}

/// Parses streaming lines from both Hold Cloud SSE and Ollama NDJSON backends.
enum AskStreamEvent: Equatable, Sendable {
    case delta(String)
    case done
    case error(String)
    case ignore
}

enum AskStreamParser {
    /// Parses one line from Hold Cloud SSE (`data: {"delta":"..."}`, `data: [DONE]`, etc.).
    static func parseSSELine(_ rawLine: String) -> AskStreamEvent {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return .ignore }
        if line.hasPrefix(":") || line.hasPrefix("event:") { return .ignore }

        let payload: String
        if line.hasPrefix("data:") {
            payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("{") {
            payload = line
        } else {
            return .ignore
        }

        if payload == "[DONE]" { return .done }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .ignore
        }

        if let err = obj["error"] as? String, !err.isEmpty {
            return .error(err)
        }
        if let errObj = obj["error"] as? [String: Any], let msg = errObj["message"] as? String {
            return .error(msg)
        }
        if let delta = obj["delta"] as? String, !delta.isEmpty {
            return .delta(delta)
        }
        if let text = obj["text"] as? String, !text.isEmpty {
            return .delta(text)
        }
        // Also support raw Gemini SSE JSON pass-through if a proxy streams it directly.
        if let candidates = obj["candidates"] as? [[String: Any]],
           let content = candidates.first?["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            if !joined.isEmpty { return .delta(joined) }
        }
        if let done = obj["done"] as? Bool, done {
            return .done
        }
        return .ignore
    }

    /// Parses one NDJSON line from Ollama `/api/chat`.
    static func parseOllamaLine(_ rawLine: String) -> AskStreamEvent {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty,
              let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .ignore
        }
        if let err = obj["error"] as? String, !err.isEmpty {
            return .error(err)
        }
        if let msg = obj["message"] as? [String: Any],
           let content = msg["content"] as? String,
           !content.isEmpty {
            return .delta(content)
        }
        if let done = obj["done"] as? Bool, done {
            return .done
        }
        return .ignore
    }
}

/// Stable anonymous installation ID used only for fair per-device rate limiting (no PII).
enum AskDeviceID {
    private static let key = "askAnonymousDeviceID"

    static var current: String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        defaults.set(fresh, forKey: key)
        return fresh
    }
}
