import XCTest

final class AskTests: XCTestCase {
    // MARK: - SSE & Ollama stream parsing

    func testSSEDeltaAndDoneParsing() {
        XCTAssertEqual(
            AskStreamParser.parseSSELine(#"data: {"delta":"Hello "}"#),
            .delta("Hello ")
        )
        XCTAssertEqual(
            AskStreamParser.parseSSELine(#"data: {"text":"world"}"#),
            .delta("world")
        )
        XCTAssertEqual(
            AskStreamParser.parseSSELine("data: [DONE]"),
            .done
        )
        XCTAssertEqual(
            AskStreamParser.parseSSELine(#"data: {"error":"Rate limited"}"#),
            .error("Rate limited")
        )
        XCTAssertEqual(AskStreamParser.parseSSELine(": keepalive"), .ignore)
        XCTAssertEqual(AskStreamParser.parseSSELine(""), .ignore)
    }

    func testRawGeminiSSEPassThrough() {
        let line = #"data: {"candidates":[{"content":{"parts":[{"text":"Fix the nil unwrap."}]}}]}"#
        XCTAssertEqual(AskStreamParser.parseSSELine(line), .delta("Fix the nil unwrap."))
    }

    func testOllamaNDJSONParsing() {
        XCTAssertEqual(
            AskStreamParser.parseOllamaLine(#"{"message":{"role":"assistant","content":"Sure"},"done":false}"#),
            .delta("Sure")
        )
        XCTAssertEqual(
            AskStreamParser.parseOllamaLine(#"{"message":{"role":"assistant","content":""},"done":true}"#),
            .done
        )
        XCTAssertEqual(
            AskStreamParser.parseOllamaLine(#"{"error":"model not found"}"#),
            .error("model not found")
        )
    }

    // MARK: - App-aware quick actions

    func testSelectionQuickActionsTakePriority() {
        let actions = AskPrompts.quickActions(
            bundleID: "com.apple.dt.Xcode",
            appName: "Xcode",
            hasSelection: true,
            hasImage: true
        )
        XCTAssertEqual(actions.count, 4)
        XCTAssertEqual(actions.first?.id, "sel-rewrite")
    }

    func testCodingAppQuickActions() {
        let actions = AskPrompts.quickActions(
            bundleID: "com.microsoft.VSCode",
            appName: "Visual Studio Code",
            hasSelection: false,
            hasImage: true
        )
        XCTAssertEqual(actions.count, 4)
        XCTAssertEqual(actions.first?.id, "code-error")
    }

    func testMessagingAppQuickActions() {
        let actions = AskPrompts.quickActions(
            bundleID: "com.tinyspeck.slackmacgap",
            appName: "Slack",
            hasSelection: false,
            hasImage: true
        )
        XCTAssertEqual(actions.count, 4)
        XCTAssertEqual(actions.first?.id, "msg-reply")
    }

    func testDesignAppQuickActions() {
        let actions = AskPrompts.quickActions(
            bundleID: "com.figma.Desktop",
            appName: "Figma",
            hasSelection: false,
            hasImage: true
        )
        XCTAssertEqual(actions.count, 4)
        XCTAssertEqual(actions.first?.id, "design-critique")
    }

    func testBrowserTabWebAppDetection() {
        let onlineTerminal = AskPrompts.quickActions(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            windowTitle: "Online Linux Terminal - Webminal",
            hasSelection: false,
            hasImage: true
        )
        XCTAssertEqual(onlineTerminal.first?.id, "code-error")

        let webGmail = AskPrompts.quickActions(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            windowTitle: "Inbox (3) - Gmail",
            hasSelection: false,
            hasImage: true
        )
        XCTAssertEqual(webGmail.first?.id, "msg-reply")

        let webFigma = AskPrompts.quickActions(
            bundleID: "company.thebrowser.Browser",
            appName: "Arc",
            windowTitle: "Hold Launch Deck – Figma",
            hasSelection: false,
            hasImage: true
        )
        XCTAssertEqual(webFigma.first?.id, "design-critique")
    }

    // MARK: - Privacy & context sanitization

    func testExcludedAppNeverIncludesScreenshot() {
        let ctx = AskContext(
            appName: "1Password",
            bundleID: "com.1password.1password",
            windowTitle: "Vault",
            selectedText: nil,
            clipboardText: "hello",
            imageJPEGData: Data([0xFF, 0xD8, 0xFF]),
            isExcludedApp: true
        )
        let payload = ctx.sanitized(includeImage: true, includeSelection: true, includeClipboard: true)
        XCTAssertNil(payload.imageJPEGData)
        XCTAssertEqual(payload.clipboardText, "hello")
    }

    func testContextClampsLongSelection() {
        let huge = String(repeating: "a", count: 500)
        let ctx = AskContext(selectedText: huge)
        let payload = ctx.sanitized(includeImage: false, includeSelection: true, includeClipboard: false, maxChars: 100)
        XCTAssertTrue(payload.selectedText?.hasSuffix("…[truncated]") == true)
        XCTAssertEqual(payload.selectedText?.prefix(100), Substring(String(repeating: "a", count: 100)))
    }

    func testQuestionDetectionForGlobalSearch() {
        XCTAssertTrue(AskPrompts.looksLikeQuestion("why is this failing?"))
        XCTAssertTrue(AskPrompts.looksLikeQuestion("explain this error"))
        XCTAssertTrue(AskPrompts.looksLikeQuestion("summarize this page"))
        XCTAssertTrue(AskPrompts.looksLikeQuestion("ask what this means"))
        XCTAssertFalse(AskPrompts.looksLikeQuestion("a?"))
        XCTAssertFalse(AskPrompts.looksLikeQuestion("slack"))
        XCTAssertFalse(AskPrompts.looksLikeQuestion("25mb"))
    }

    func testSSEEdgeCasesAndMalformedLines() {
        XCTAssertEqual(AskStreamParser.parseSSELine("data: {not-valid-json"), .ignore)
        XCTAssertEqual(AskStreamParser.parseSSELine("event: ping"), .ignore)
        XCTAssertEqual(
            AskStreamParser.parseSSELine(#"data: {"error":{"message":"Quota exceeded"}}"#),
            .error("Quota exceeded")
        )
        XCTAssertEqual(
            AskStreamParser.parseSSELine(#"data: {"done":true}"#),
            .done
        )
        XCTAssertEqual(
            AskStreamParser.parseSSELine(#"data: {"delta":""}"#),
            .ignore
        )
    }

    func testContextDisplayTitleAndWordCount() {
        let withTitle = AskContext(appName: "Xcode", windowTitle: "NotchController.swift", selectedText: "let x = 1\nlet y = 2")
        XCTAssertEqual(withTitle.displayTitle, "NotchController.swift")
        XCTAssertEqual(withTitle.selectionWordCount, 8)

        let appOnly = AskContext(appName: "Safari", windowTitle: "   ")
        XCTAssertEqual(appOnly.displayTitle, "Safari")

        let fallback = AskContext(appName: nil, windowTitle: nil, sourceLabel: "Active window")
        XCTAssertEqual(fallback.displayTitle, "Active window")
    }

    func testDefaultEndpointUsesLiveHTTPSProxy() {
        XCTAssertTrue(AskPrompts.defaultEndpoint.hasPrefix("https://"))
        XCTAssertTrue(AskPrompts.defaultEndpoint.contains("hold-vercel-ask.vercel.app/api/ask"))
    }
}
