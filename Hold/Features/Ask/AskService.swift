import Foundation

enum AskServiceError: LocalizedError {
    case invalidEndpoint
    case httpStatus(Int, String)
    case backendNotDeployed
    case rateLimited(String?)
    case timedOut
    case offline
    case ollamaNotRunning
    case noOllamaModels
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "Invalid Ask endpoint URL. Check Settings → Ask."
        case .backendNotDeployed:
            return "Hold Cloud Ask endpoint isn\u{2019}t reachable right now. Try again in a moment, or switch to Local Ollama in Settings."
        case .rateLimited(let msg):
            return msg ?? "You\u{2019}ve hit the temporary Ask rate limit. Try again in a moment, or switch to Local Ollama in Settings."
        case .timedOut:
            return "Hold Cloud took a bit too long to reply. Tap Retry — it usually succeeds right away."
        case .offline:
            return "You appear to be offline. Connect to the internet, or switch to Local Ollama in Settings."
        case .httpStatus(let code, let msg):
            return msg.isEmpty ? "Ask request failed (HTTP \(code))." : msg
        case .ollamaNotRunning:
            return "Couldn\u{2019}t reach Ollama at your local URL. Start Ollama (ollama serve) or switch to Hold Cloud in Settings."
        case .noOllamaModels:
            return "No Ollama models found. Run `ollama pull qwen2.5vl:7b` (or any model) in Terminal."
        case .emptyResponse:
            return "No response received. Try asking again."
        }
    }
}

/// Streaming client for Hold Cloud (Vercel → Gemini 2.5 Flash) and Local Only (Ollama).
enum AskService {
    struct Configuration: Sendable {
        let mode: AskBackendMode
        let cloudEndpoint: String
        let ollamaURL: String
        let ollamaModel: String
    }

    struct Turn: Sendable {
        let role: AskMessage.Role
        let text: String
    }

    /// Streams tokens back via `onDelta`. Throws `AskServiceError` on failure.
    static func stream(
        prompt: String,
        history: [Turn],
        context: AskPayloadContext,
        config: Configuration,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        switch config.mode {
        case .cloud:
            try await streamCloud(prompt: prompt, history: history, context: context, endpoint: config.cloudEndpoint, onDelta: onDelta)
        case .localOllama:
            try await streamOllama(prompt: prompt, history: history, context: context, config: config, onDelta: onDelta)
        }
    }

    /// Fetches locally installed Ollama model names for the Settings picker.
    static func fetchOllamaModels(baseURL: String) async -> [String] {
        let clean = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(clean)/api/tags") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return []
        }
        return models.compactMap { $0["name"] as? String }
    }

    // MARK: - Hold Cloud (Vercel SSE → Gemini 2.5 Flash)

    private static func streamCloud(
        prompt: String,
        history: [Turn],
        context: AskPayloadContext,
        endpoint: String,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedEndpoint), url.scheme?.hasPrefix("http") == true else {
            throw AskServiceError.invalidEndpoint
        }

        var body: [String: Any] = [
            "prompt": prompt,
            "systemPrompt": AskPrompts.systemPrompt,
            "history": history.suffix(8).map { ["role": $0.role.rawValue, "text": $0.text] },
            "deviceId": AskDeviceID.current,
        ]

        var ctxObj: [String: Any] = [:]
        if let appName = context.appName, !appName.isEmpty { ctxObj["appName"] = appName }
        if let title = context.windowTitle, !title.isEmpty { ctxObj["windowTitle"] = title }
        if let sel = context.selectedText, !sel.isEmpty { ctxObj["selectedText"] = sel }
        if let clip = context.clipboardText, !clip.isEmpty { ctxObj["clipboardText"] = clip }
        if !ctxObj.isEmpty { body["context"] = ctxObj }

        if let jpeg = context.imageJPEGData, !jpeg.isEmpty {
            body["imageBase64"] = jpeg.base64EncodedString()
            body["imageMimeType"] = "image/jpeg"
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue(AskDeviceID.current, forHTTPHeaderField: "X-Hold-Device")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: req)
        } catch {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain {
                switch nsErr.code {
                case NSURLErrorTimedOut:
                    throw AskServiceError.timedOut
                case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                    throw AskServiceError.offline
                default:
                    break
                }
            }
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw AskServiceError.emptyResponse
        }

        if !(200..<300).contains(http.statusCode) {
            var errBody = ""
            for try await line in bytes.lines {
                errBody += line
                if errBody.count > 800 { break }
            }
            if http.statusCode == 404 {
                throw AskServiceError.backendNotDeployed
            }
            if http.statusCode == 504 {
                throw AskServiceError.timedOut
            }
            let parsedMsg = extractErrorMessage(from: errBody)
            if http.statusCode == 429 {
                throw AskServiceError.rateLimited(parsedMsg)
            }
            throw AskServiceError.httpStatus(http.statusCode, parsedMsg ?? "Server returned HTTP \(http.statusCode).")
        }

        var receivedAny = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            switch AskStreamParser.parseSSELine(line) {
            case .delta(let text):
                receivedAny = true
                await onDelta(text)
            case .done:
                break
            case .error(let msg):
                throw AskServiceError.httpStatus(500, msg)
            case .ignore:
                continue
            }
        }

        if !receivedAny {
            throw AskServiceError.emptyResponse
        }
    }

    // MARK: - Local Only (Ollama /api/chat)

    private static func streamOllama(
        prompt: String,
        history: [Turn],
        context: AskPayloadContext,
        config: Configuration,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        let base = config.ollamaURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/chat") else {
            throw AskServiceError.invalidEndpoint
        }

        let resolvedModel: String
        let chosen = config.ollamaModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !chosen.isEmpty {
            resolvedModel = chosen
        } else {
            let installed = await fetchOllamaModels(baseURL: base)
            guard !installed.isEmpty else {
                throw AskServiceError.noOllamaModels
            }
            // Prefer vision-capable local models automatically when available.
            let preferred = installed.first { m in
                let l = m.lowercased()
                return l.contains("vl") || l.contains("vision") || l.contains("llava") || l.contains("gemma3") || l.contains("minicpm")
            }
            resolvedModel = preferred ?? installed[0]
        }

        var messages: [[String: Any]] = [
            ["role": "system", "content": AskPrompts.systemPrompt],
        ]
        for turn in history.suffix(8) {
            messages.append(["role": turn.role.rawValue, "content": turn.text])
        }

        var userParts: [String] = []
        if let app = context.appName {
            let win = context.windowTitle.map { " — \($0)" } ?? ""
            userParts.append("Active app: \(app)\(win)")
        }
        if let sel = context.selectedText {
            userParts.append("Selected text:\n\"\"\"\n\(sel)\n\"\"\"")
        }
        if let clip = context.clipboardText {
            userParts.append("Clipboard:\n\"\"\"\n\(clip)\n\"\"\"")
        }
        userParts.append(prompt)

        var userMsg: [String: Any] = [
            "role": "user",
            "content": userParts.joined(separator: "\n\n"),
        ]
        if let jpeg = context.imageJPEGData, !jpeg.isEmpty {
            userMsg["images"] = [jpeg.base64EncodedString()]
        }
        messages.append(userMsg)

        let payload: [String: Any] = [
            "model": resolvedModel,
            "stream": true,
            "messages": messages,
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: req)
        } catch {
            if (error as NSError).domain == NSURLErrorDomain {
                throw AskServiceError.ollamaNotRunning
            }
            throw error
        }

        guard let http = response as? HTTPURLResponse else {
            throw AskServiceError.emptyResponse
        }
        if !(200..<300).contains(http.statusCode) {
            var errBody = ""
            for try await line in bytes.lines {
                errBody += line
                if errBody.count > 600 { break }
            }
            throw AskServiceError.httpStatus(http.statusCode, extractErrorMessage(from: errBody) ?? "Ollama error (HTTP \(http.statusCode)).")
        }

        var receivedAny = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            switch AskStreamParser.parseOllamaLine(line) {
            case .delta(let text):
                receivedAny = true
                await onDelta(text)
            case .done:
                break
            case .error(let msg):
                throw AskServiceError.httpStatus(500, msg)
            case .ignore:
                continue
            }
        }
        if !receivedAny {
            throw AskServiceError.emptyResponse
        }
    }

    private static func extractErrorMessage(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? String, !err.isEmpty { return err }
            if let errObj = obj["error"] as? [String: Any], let msg = errObj["message"] as? String { return msg }
            if let msg = obj["message"] as? String, !msg.isEmpty { return msg }
        }
        return nil
    }
}
