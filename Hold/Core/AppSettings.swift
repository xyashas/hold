// CONTRACT FILE — owned by Claude.
import AppKit
import ServiceManagement

/// Which modifier pair opens Hold when held.
enum TriggerKeys: String, CaseIterable, Identifiable, Codable {
    case optionCommand, controlOption, controlCommand

    var id: String { rawValue }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .optionCommand: return [.option, .command]
        case .controlOption: return [.control, .option]
        case .controlCommand: return [.control, .command]
        }
    }

    /// Key symbols in display order, e.g. ["⌥", "⌘"].
    var symbols: [String] {
        switch self {
        case .optionCommand: return ["⌥", "⌘"]
        case .controlOption: return ["⌃", "⌥"]
        case .controlCommand: return ["⌃", "⌘"]
        }
    }

    var label: String { symbols.joined() }
}

/// All user preferences. Every property persists to UserDefaults on change.
@MainActor final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    static let defaultExcludedApps = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.apple.keychainaccess", "com.apple.Passwords", "com.lastpass.LastPass",
        "com.dashlane.dashlanephonefinal", "org.keepassxc.keepassxc",
    ]

    /// Allowed values for `historyLimit`; 0 means unlimited.
    static let historyLimitOptions = [100, 500, 2000, 0]

    private let d = UserDefaults.standard

    @Published var trigger: TriggerKeys { didSet { d.set(trigger.rawValue, forKey: "trigger") } }
    @Published var hoverToPeek: Bool { didSet { d.set(hoverToPeek, forKey: "hoverToPeek") } }
    @Published var copyToasts: Bool { didSet { d.set(copyToasts, forKey: "copyToasts") } }
    /// Max clipboard items kept (pinned items never count). 0 = unlimited.
    @Published var historyLimit: Int { didSet { d.set(historyLimit, forKey: "historyLimit") } }
    @Published var excludedBundleIDs: [String] { didSet { d.set(excludedBundleIDs, forKey: "excludedBundleIDs") } }
    @Published var onboardingDone: Bool { didSet { d.set(onboardingDone, forKey: "onboardingDone") } }
    /// Soft system sounds on open and paste. Off by default.
    @Published var soundEffects: Bool { didSet { d.set(soundEffects, forKey: "soundEffects") } }
    /// Copying two different things in a row (no paste between) starts Collect by itself. On by default.
    @Published var autoCollect: Bool { didSet { d.set(autoCollect, forKey: "autoCollect") } }
    /// Enable the Fit file-shrinking drop zone and Shelf Fit actions. On by default.
    @Published var fitEnabled: Bool { didSet { d.set(fitEnabled, forKey: "fitEnabled") } }
    /// Automatically pick the upload limit matching the frontmost app or browser tab. On by default.
    @Published var fitAutoDetectApp: Bool { didSet { d.set(fitAutoDetectApp, forKey: "fitAutoDetectApp") } }
    /// Last app preset selected in Fit (e.g. "discord", "gmail", "whatsapp").
    @Published var fitLastPresetID: String { didSet { d.set(fitLastPresetID, forKey: "fitLastPresetID") } }
    /// Enable Ask Your Screen (⌥⌘A and the Ask tab). On by default.
    @Published var askEnabled: Bool { didSet { d.set(askEnabled, forKey: "askEnabled") } }
    /// Which AI backend powers Ask: Hold Cloud (zero setup) or Local Only (Ollama).
    @Published var askBackendMode: AskBackendMode { didSet { d.set(askBackendMode.rawValue, forKey: "askBackendMode") } }
    /// Cloud proxy endpoint for Ask (defaults to Hold's Vercel proxy).
    @Published var askEndpointURL: String { didSet { d.set(askEndpointURL, forKey: "askEndpointURL") } }
    /// Local Ollama base URL when running in Local Only mode.
    @Published var askOllamaURL: String { didSet { d.set(askOllamaURL, forKey: "askOllamaURL") } }
    /// Optional explicit Ollama model name (empty = auto-pick first installed vision/chat model).
    @Published var askOllamaModel: String { didSet { d.set(askOllamaModel, forKey: "askOllamaModel") } }
    /// Keep Hold's notch panel and overlays invisible to Zoom/Meet screen shares and screen recordings. On by default.
    @Published var hideFromScreenCapture: Bool { didSet { d.set(hideFromScreenCapture, forKey: "hideFromScreenCapture") } }
    @Published var launchAtLogin: Bool {
        didSet {
            do {
                if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Hold: launch at login change failed: \(error.localizedDescription)")
            }
        }
    }

    private init() {
        trigger = TriggerKeys(rawValue: d.string(forKey: "trigger") ?? "") ?? .optionCommand
        hoverToPeek = d.object(forKey: "hoverToPeek") as? Bool ?? false
        copyToasts = d.object(forKey: "copyToasts") as? Bool ?? true
        historyLimit = d.object(forKey: "historyLimit") as? Int ?? 500
        excludedBundleIDs = d.stringArray(forKey: "excludedBundleIDs") ?? AppSettings.defaultExcludedApps
        onboardingDone = d.bool(forKey: "onboardingDone")
        soundEffects = d.bool(forKey: "soundEffects")
        autoCollect = d.object(forKey: "autoCollect") as? Bool ?? true
        fitEnabled = d.object(forKey: "fitEnabled") as? Bool ?? true
        fitAutoDetectApp = d.object(forKey: "fitAutoDetectApp") as? Bool ?? true
        fitLastPresetID = d.string(forKey: "fitLastPresetID") ?? "discord"
        askEnabled = d.object(forKey: "askEnabled") as? Bool ?? true
        askBackendMode = AskBackendMode(rawValue: d.string(forKey: "askBackendMode") ?? "") ?? .cloud
        let savedEndpoint = d.string(forKey: "askEndpointURL")
        if savedEndpoint == nil || savedEndpoint == "https://holdformac.vercel.app/api/ask" {
            askEndpointURL = AskPrompts.defaultEndpoint
        } else {
            askEndpointURL = savedEndpoint ?? AskPrompts.defaultEndpoint
        }
        askOllamaURL = d.string(forKey: "askOllamaURL") ?? AskPrompts.defaultOllamaURL
        askOllamaModel = d.string(forKey: "askOllamaModel") ?? ""
        hideFromScreenCapture = d.object(forKey: "hideFromScreenCapture") as? Bool ?? true
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
