import Foundation

/// App upload/attachment categories for Hold's Fit feature.
enum FitCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case messaging = "Messaging"
    case email = "Email"
    case work = "Work & Dev"
    case social = "Social & Web"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .messaging: return "bubble.left.and.bubble.right.fill"
        case .email: return "envelope.fill"
        case .work: return "briefcase.fill"
        case .social: return "globe"
        }
    }
}

/// A real-world app or service file-size limit preset for Fit.
struct FitPreset: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let name: String
    let category: FitCategory
    /// Target limit in megabytes (decimal MB, e.g. 10 = 10 MB, 1000 = 1 GB).
    let limitMB: Double
    let symbol: String
    let accentHex: UInt32
    /// Whether the icon glyph inside the colored square badge should be dark (e.g. Notion white badge).
    var darkGlyph: Bool = false
    let subtitle: String
    /// macOS bundle identifiers used to auto-detect this app when frontmost.
    let bundleIDs: [String]
    /// Keywords matched against browser window titles when using web apps.
    let titleHints: [String]
    /// Whether this preset appears in the primary 2-column grid before "More apps".
    let isQuickDefault: Bool

    var limitBytes: Int64 {
        Int64((limitMB * 1_000_000).rounded())
    }

    var shortLimit: String {
        if limitMB >= 1000 {
            let gb = limitMB / 1000
            return gb.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(gb)) GB" : String(format: "%.1f GB", gb)
        }
        return limitMB.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(limitMB)) MB" : String(format: "%.1f MB", limitMB)
    }

    static func custom(mb: Double) -> FitPreset {
        let clamped = max(0.5, min(mb, 4096))
        let label = clamped.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(clamped)) MB" : String(format: "%.1f MB", clamped)
        return FitPreset(
            id: "custom-\(clamped)",
            name: "Custom · \(label)",
            category: .work,
            limitMB: clamped,
            symbol: "slider.horizontal.3",
            accentHex: 0x7C6CFF,
            subtitle: "Under \(label)",
            bundleIDs: [],
            titleHints: [],
            isQuickDefault: false
        )
    }

    /// The 7 flagship app tiles shown on the main Fit screen alongside the "More" tile.
    static let featuredIDs: [String] = [
        "gmail", "slack",
        "discord", "whatsapp",
        "imessage", "x",
        "notion"
    ]

    static var featured: [FitPreset] {
        featuredIDs.compactMap { byID($0) }
    }

    static var morePresets: [FitPreset] {
        let featuredSet = Set(featuredIDs)
        return all.filter { !featuredSet.contains($0.id) }
    }

    /// Comprehensive catalog of 27 popular apps and services with their real attachment/upload limits.
    static let all: [FitPreset] = [
        // MARK: Flagship 7 + Messaging
        FitPreset(
            id: "gmail", name: "Gmail", category: .email, limitMB: 25,
            symbol: "envelope.fill", accentHex: 0xF1554C, subtitle: "Under 25 MB",
            bundleIDs: ["com.mimestream.Mimestream"],
            titleHints: ["gmail", "mail.google.com"], isQuickDefault: true
        ),
        FitPreset(
            id: "slack", name: "Slack", category: .work, limitMB: 1000,
            symbol: "number", accentHex: 0x9B51E0, subtitle: "Plays inline · 1 GB",
            bundleIDs: ["com.tinyspeck.slackmacgap"],
            titleHints: ["slack"], isQuickDefault: true
        ),
        FitPreset(
            id: "discord", name: "Discord", category: .messaging, limitMB: 10,
            symbol: "bubble.left.and.bubble.right.fill", accentHex: 0x5865F2, subtitle: "Under 10 MB",
            bundleIDs: ["com.hnc.Discord", "com.hnc.DiscordPTB", "com.hnc.DiscordCanary"],
            titleHints: ["discord"], isQuickDefault: true
        ),
        FitPreset(
            id: "whatsapp", name: "WhatsApp", category: .messaging, limitMB: 100,
            symbol: "phone.fill", accentHex: 0x25D366, subtitle: "HD, tiny · 100 MB",
            bundleIDs: ["net.whatsapp.WhatsApp", "desktop.WhatsApp"],
            titleHints: ["whatsapp"], isQuickDefault: true
        ),
        FitPreset(
            id: "imessage", name: "iMessage", category: .messaging, limitMB: 100,
            symbol: "message.fill", accentHex: 0x34C759, subtitle: "Full quality · 100 MB",
            bundleIDs: ["com.apple.MobileSMS"], titleHints: [], isQuickDefault: true
        ),
        FitPreset(
            id: "x", name: "X", category: .social, limitMB: 5,
            symbol: "xmark", accentHex: 0x2A2A32, subtitle: "1080p · Under 5 MB",
            bundleIDs: [], titleHints: [" / x", "twitter"], isQuickDefault: true
        ),
        FitPreset(
            id: "notion", name: "Notion", category: .work, limitMB: 5,
            symbol: "doc.text.fill", accentHex: 0xF2F2F7, darkGlyph: true, subtitle: "Web-light · 5 MB",
            bundleIDs: ["notion.id"],
            titleHints: ["notion"], isQuickDefault: true
        ),

        // MARK: More Messaging
        FitPreset(
            id: "discord-nitro", name: "Discord Nitro", category: .messaging, limitMB: 50,
            symbol: "sparkles", accentHex: 0x7984F5, subtitle: "Under 50 MB",
            bundleIDs: [], titleHints: [], isQuickDefault: false
        ),
        FitPreset(
            id: "messenger", name: "Messenger", category: .messaging, limitMB: 25,
            symbol: "bolt.horizontal.circle.fill", accentHex: 0x0084FF, subtitle: "Under 25 MB",
            bundleIDs: ["com.facebook.archon", "com.facebook.archon.developerID"],
            titleHints: ["messenger"], isQuickDefault: false
        ),
        FitPreset(
            id: "signal", name: "Signal", category: .messaging, limitMB: 100,
            symbol: "lock.bubble.fill", accentHex: 0x3A76F0, subtitle: "Under 100 MB",
            bundleIDs: ["org.whispersystems.signal-desktop"], titleHints: [], isQuickDefault: false
        ),
        FitPreset(
            id: "teams", name: "Teams", category: .messaging, limitMB: 250,
            symbol: "person.3.fill", accentHex: 0x6264A7, subtitle: "Under 250 MB",
            bundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"],
            titleHints: ["microsoft teams"], isQuickDefault: false
        ),
        FitPreset(
            id: "telegram", name: "Telegram", category: .messaging, limitMB: 2000,
            symbol: "paperplane.fill", accentHex: 0x26A5E4, subtitle: "Under 2 GB",
            bundleIDs: ["ru.keepcoder.Telegram", "org.telegram.desktop"],
            titleHints: ["telegram"], isQuickDefault: false
        ),

        // MARK: More Email
        FitPreset(
            id: "apple-mail", name: "Apple Mail", category: .email, limitMB: 20,
            symbol: "envelope.open.fill", accentHex: 0x4DA3FF, subtitle: "Under 20 MB",
            bundleIDs: ["com.apple.mail"], titleHints: [], isQuickDefault: false
        ),
        FitPreset(
            id: "outlook", name: "Outlook", category: .email, limitMB: 20,
            symbol: "tray.full.fill", accentHex: 0x0078D4, subtitle: "Under 20 MB",
            bundleIDs: ["com.microsoft.Outlook"],
            titleHints: ["outlook"], isQuickDefault: false
        ),
        FitPreset(
            id: "proton-mail", name: "Proton Mail", category: .email, limitMB: 25,
            symbol: "shield.lefthalf.filled", accentHex: 0x6D4AFF, subtitle: "Under 25 MB",
            bundleIDs: ["ch.protonmail.desktop"],
            titleHints: ["proton mail"], isQuickDefault: false
        ),
        FitPreset(
            id: "spark", name: "Spark", category: .email, limitMB: 25,
            symbol: "sparkle", accentHex: 0x4A90E2, subtitle: "Under 25 MB",
            bundleIDs: ["com.readdle.SparkDesktop", "com.readdle.smartemail-Mac"],
            titleHints: [], isQuickDefault: false
        ),
        FitPreset(
            id: "yahoo-mail", name: "Yahoo Mail", category: .email, limitMB: 25,
            symbol: "at", accentHex: 0x720E9E, subtitle: "Under 25 MB",
            bundleIDs: [], titleHints: ["yahoo mail"], isQuickDefault: false
        ),

        // MARK: More Work & Dev
        FitPreset(
            id: "github", name: "GitHub", category: .work, limitMB: 10,
            symbol: "chevron.left.forwardslash.chevron.right", accentHex: 0x3D3952, subtitle: "Issues & PRs · 10 MB",
            bundleIDs: ["com.github.GitHubClient"],
            titleHints: ["github"], isQuickDefault: false
        ),
        FitPreset(
            id: "linear", name: "Linear", category: .work, limitMB: 10,
            symbol: "circle.lefthalf.filled", accentHex: 0x5E6AD2, subtitle: "Under 10 MB",
            bundleIDs: ["com.linear"],
            titleHints: ["linear"], isQuickDefault: false
        ),
        FitPreset(
            id: "jira", name: "Jira", category: .work, limitMB: 10,
            symbol: "checklist", accentHex: 0x2684FF, subtitle: "Under 10 MB",
            bundleIDs: [], titleHints: ["jira"], isQuickDefault: false
        ),
        FitPreset(
            id: "trello", name: "Trello", category: .work, limitMB: 10,
            symbol: "rectangle.split.3x1.fill", accentHex: 0x0079BF, subtitle: "Under 10 MB",
            bundleIDs: ["com.atlassian.trello"],
            titleHints: ["trello"], isQuickDefault: false
        ),
        FitPreset(
            id: "figma", name: "Figma", category: .work, limitMB: 100,
            symbol: "paintbrush.pointed.fill", accentHex: 0xA259FF, subtitle: "Under 100 MB",
            bundleIDs: ["com.figma.Desktop"],
            titleHints: ["figma"], isQuickDefault: false
        ),

        // MARK: More Social & Web
        FitPreset(
            id: "instagram", name: "Instagram", category: .social, limitMB: 30,
            symbol: "camera.fill", accentHex: 0xE1306C, subtitle: "Under 30 MB",
            bundleIDs: [], titleHints: ["instagram"], isQuickDefault: false
        ),
        FitPreset(
            id: "linkedin", name: "LinkedIn", category: .social, limitMB: 100,
            symbol: "person.crop.square.fill", accentHex: 0x0A66C2, subtitle: "PDF & media · 100 MB",
            bundleIDs: [], titleHints: ["linkedin"], isQuickDefault: false
        ),
        FitPreset(
            id: "reddit", name: "Reddit", category: .social, limitMB: 20,
            symbol: "bubble.middle.bottom.fill", accentHex: 0xFF4500, subtitle: "Under 20 MB",
            bundleIDs: [], titleHints: ["reddit"], isQuickDefault: false
        ),
        FitPreset(
            id: "substack", name: "Substack", category: .social, limitMB: 10,
            symbol: "newspaper.fill", accentHex: 0xFF6719, subtitle: "Under 10 MB",
            bundleIDs: [], titleHints: ["substack"], isQuickDefault: false
        ),
        FitPreset(
            id: "web-form", name: "Upload", category: .social, limitMB: 2,
            symbol: "arrow.up.square.fill", accentHex: 0x3B82F6, subtitle: "Form limit · 2 MB",
            bundleIDs: [], titleHints: [], isQuickDefault: false
        ),
    ]

    static func byID(_ id: String) -> FitPreset? {
        all.first { $0.id == id }
    }

    static var defaultPreset: FitPreset {
        byID("gmail") ?? all[0]
    }
}

/// Pure mathematical & detection helpers for Fit (unit-tested in HoldTests).
enum FitMath {
    /// Computes target video bitrate in bits/second given target file bytes, duration,
    /// audio bitrate, and a safety margin (default 5% for container overhead).
    static func videoBitrate(
        targetBytes: Int64,
        durationSeconds: Double,
        audioBitrate: Int = 128_000,
        safetyMargin: Double = 0.05
    ) -> Int {
        guard targetBytes > 0, durationSeconds > 0.05 else { return 500_000 }
        let usableBits = Double(targetBytes) * 8.0 * max(0.5, min(1.0, 1.0 - safetyMargin))
        let totalBitrate = usableBits / durationSeconds
        let videoBits = totalBitrate - Double(max(0, audioBitrate))
        return max(120_000, Int(videoBits.rounded(.down)))
    }

    /// Computes a recommended audio bitrate based on target budget so tiny files don't
    /// spend all their bytes on audio.
    static func audioBitrate(targetBytes: Int64, durationSeconds: Double) -> Int {
        guard targetBytes > 0, durationSeconds > 0.1 else { return 128_000 }
        let totalBps = (Double(targetBytes) * 8.0) / durationSeconds
        if totalBps < 400_000 { return 64_000 }
        if totalBps < 900_000 { return 96_000 }
        return 128_000
    }

    /// Returns a resolution scale factor (0.25...1.0) so bits-per-pixel-per-frame stays
    /// crisp rather than producing severe macroblocking at low bitrates.
    static func recommendedVideoScale(
        bitrate: Int,
        width: Double,
        height: Double,
        fps: Double = 30
    ) -> Double {
        guard width > 0, height > 0, fps > 0, bitrate > 0 else { return 1.0 }
        let pixelsPerSec = width * height * fps
        let bpp = Double(bitrate) / pixelsPerSec
        let minHealthyBpp = 0.065
        if bpp >= minHealthyBpp { return 1.0 }
        let rawScale = sqrt(bpp / minHealthyBpp)
        // Clamp between 0.25 and 1.0, and snap cleanly to nearest 0.05 step.
        let clamped = max(0.25, min(1.0, rawScale))
        return (clamped * 20).rounded() / 20
    }

    /// Binary-searches compression quality in `[minQuality, maxQuality]` to find the
    /// highest quality whose measured size fits within `targetBytes`.
    /// Assumes `measure(q)` is monotonically non-decreasing with `q`.
    static func binarySearchQuality(
        minQuality: Double = 0.08,
        maxQuality: Double = 0.94,
        iterations: Int = 8,
        targetBytes: Int64,
        measure: (Double) throws -> Int64
    ) rethrows -> (quality: Double, bytes: Int64)? {
        guard targetBytes > 0, minQuality <= maxQuality, iterations > 0 else { return nil }

        // Fast check at maxQuality first: if highest quality already fits, return immediately.
        let maxSize = try measure(maxQuality)
        if maxSize <= targetBytes {
            return (maxQuality, maxSize)
        }

        // Check if even minQuality fits; if not, caller should downscale.
        let minSize = try measure(minQuality)
        if minSize > targetBytes {
            return nil
        }

        var lo = minQuality
        var hi = maxQuality
        var best: (quality: Double, bytes: Int64) = (minQuality, minSize)

        for _ in 0..<iterations {
            let mid = (lo + hi) * 0.5
            let size = try measure(mid)
            if size <= targetBytes {
                best = (mid, size)
                lo = mid
            } else {
                hi = mid
            }
        }
        return best
    }

    /// Generates descending max-pixel-size steps (default ×0.85) for image downscaling.
    static func scaleSteps(
        initialDimension: Int,
        factor: Double = 0.85,
        minDimension: Int = 320,
        maxSteps: Int = 10
    ) -> [Int] {
        guard initialDimension > minDimension, factor > 0.1, factor < 1.0 else { return [] }
        var steps: [Int] = []
        var cur = Double(initialDimension)
        for _ in 0..<maxSteps {
            cur *= factor
            let dim = Int(cur.rounded())
            if dim < minDimension { break }
            if let last = steps.last, dim >= last { break }
            steps.append(dim)
        }
        return steps
    }

    /// Auto-detects the best matching FitPreset from a frontmost application's bundle ID
    /// and optional focused window title (for web apps like Gmail, GitHub, Discord, Notion).
    static func presetForFrontmostApp(bundleID: String?, windowTitle: String?) -> FitPreset? {
        if let bundleID, !bundleID.isEmpty {
            if let direct = FitPreset.all.first(where: { $0.bundleIDs.contains(bundleID) }) {
                return direct
            }
        }
        if let title = windowTitle?.lowercased(), !title.isEmpty {
            for preset in FitPreset.all where !preset.titleHints.isEmpty {
                if preset.titleHints.contains(where: { title.contains($0) }) {
                    return preset
                }
            }
        }
        return nil
    }

    /// Formats a byte count cleanly for the Fit card (e.g. "48.2 MB", "9.6 MB", "840 KB").
    static func formattedSize(_ bytes: Int64) -> String {
        let absBytes = max(0, bytes)
        if absBytes >= 1_000_000_000 {
            return String(format: "%.2f GB", Double(absBytes) / 1_000_000_000)
        }
        if absBytes >= 1_000_000 {
            return String(format: "%.1f MB", Double(absBytes) / 1_000_000)
        }
        if absBytes >= 1_000 {
            return String(format: "%.0f KB", Double(absBytes) / 1_000)
        }
        return "\(absBytes) B"
    }

    /// Percent reduction between original and final size (0...99).
    static func savingsPercent(original: Int64, final: Int64) -> Int {
        guard original > 0, final < original else { return 0 }
        let ratio = Double(original - final) / Double(original)
        return min(99, max(1, Int((ratio * 100).rounded())))
    }
}
