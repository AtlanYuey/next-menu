import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What one recognition attempt sends.
struct RecognitionRequest: Sendable {
    /// JPEG data, already scaled down.
    var images: [Data]
    /// On-device OCR text for services without image input.
    var ocrText: String?
    var context: RecognitionContext
}

struct ModelInfo: Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    /// nil when the provider does not say.
    var supportsImages: Bool?
}

extension ModelInfo {
    /// Whether the model can read the photo itself, from the provider when it
    /// says and otherwise from the name.
    var seesImages: Bool { supportsImages ?? Self.looksVisual(id) }

    /// Embeddings, speech, image generation and the like cannot do the job.
    var isChatModel: Bool {
        let id = id.lowercased()
        let excluded = ["embed", "tts", "whisper", "transcribe", "audio", "realtime", "speech", "moderation", "rerank",
                        "dall-e", "gpt-image", "imagen", "image-generation", "-image-", "veo", "sora", "seedream", "seedance",
                        "wanx", "cogview", "cogvideo", "kolors", "flux", "stable-diffusion", "-ocr", "guard", "search"]
        return !excluded.contains { id.contains($0) }
    }

    static func looksVisual(_ id: String) -> Bool {
        let id = id.lowercased()
        let markers = ["vision", "-vl", "vl-", "omni", "4o", "gpt-4.1", "gpt-5", "claude", "gemini", "gemma-3",
                       "pixtral", "llava", "llama-4", "grok-4", "grok-2-vision", "kimi-k2.5", "kimi-latest", "doubao-seed",
                       "step-1v", "step-1o", "step-3", "minimax-vl", "ernie-4.5-vl", "ernie-4.5-turbo-vl", "-ui-", "mistral-medium",
                       "mistral-small", "qvq"]
        if markers.contains(where: { id.contains($0) }) { return true }
        // glm-4v, glm-4.5v, glm-4.6v-flash …; OpenAI o3, o4-mini …
        let patterns = [#"glm-\d(\.\d+)?v"#, #"(^|/)o[34](-|$)"#]
        return patterns.contains { id.range(of: $0, options: .regularExpression) != nil }
    }

    /// The order the picker shows. Anthropic lists newest first, which is
    /// worth keeping; other lists come in no useful order and are sorted.
    static func arranged(_ models: [ModelInfo], style: APIStyle) -> [ModelInfo] {
        guard style != .anthropic else { return models }
        return models.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// A first choice when the service has no model yet: the newest chat
    /// model that can read the photo (any chat model for a text-only
    /// service), passing over premium and experimental tiers where the
    /// provider offers a plain one.
    static func suggested(in models: [ModelInfo], style: APIStyle, needsImages: Bool) -> ModelInfo? {
        let usable = models.filter { $0.isChatModel && (!needsImages || $0.seesImages) }
        // Anthropic lists its newest model first.
        if style == .anthropic { return usable.first ?? models.first }
        let avoided = ["-pro", "preview", "experimental", "-exp", "deep-research", "thinking", "-max"]
        let plain = usable.filter { model in !avoided.contains { model.id.lowercased().contains($0) } }
        let newestFirst = { (list: [ModelInfo]) in
            list.sorted { $0.id.localizedStandardCompare($1.id) == .orderedDescending }
        }
        return newestFirst(plain).first ?? newestFirst(usable).first ?? models.first
    }
}

/// Talks to Anthropic and OpenAI-compatible endpoints. Keys stay on each
/// request; nothing is cached, stored or followed through redirects.
struct HTTPMenuClient: Sendable {
    static let anthropicVersion = "2026-10-21"
    /// Models that accept server-side refusal fallbacks.
    static let fallbackModels: Set<String> = ["claude-fable-5-2", "claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5"]

    private let session: URLSession

    static let sharedSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 300
        #if !canImport(FoundationNetworking)
        configuration.waitsForConnectivity = false
        #endif
        return URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }()

    init(session: URLSession = HTTPMenuClient.sharedSession) {
        self.session = session
    }

    // MARK: Recognition

    @concurrent
    func recognize(service: AIService, apiKey: String, request: RecognitionRequest) async throws -> MenuOutput {
        try service.validate()
        if service.auth != .none && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw AIError.missingKey }
        if request.ocrText == nil && request.images.isEmpty { throw AIError.noMenuFound }
        var lastError: (any Error)?
        // Transient failures get a second try; a malformed answer gets one too.
        for attempt in 0..<3 {
            do {
                let text: String
                switch service.style {
                case .anthropic: text = try await anthropic(service: service, apiKey: apiKey, request: request)
                case .openAI: text = try await openAI(service: service, apiKey: apiKey, request: request)
                case .appleOnDevice, .applePrivateCloud: throw AIError.unavailable("Apple 模型由 App 直接调用。")
                }
                return try MenuOutput.decode(from: text)
            } catch let error as AIError {
                lastError = error
                if error == .invalidResponse, attempt == 0 { continue }
                guard error.isRetryable, attempt < 2 else { throw error }
                try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 1_500_000_000)
            }
        }
        throw lastError ?? AIError.invalidResponse
    }

    // MARK: Anthropic Messages API

    func anthropicBody(service: AIService, request: RecognitionRequest, structured: Bool, fallbacks: Bool) throws -> [String: Any] {
        var content: [[String: Any]] = []
        if let ocr = request.ocrText {
            content.append(["type": "text", "text": MenuPrompt.userText(request.context, ocrText: ocr)])
        } else {
            for image in request.images {
                content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString()]])
            }
            content.append(["type": "text", "text": MenuPrompt.userText(request.context)])
        }
        var body: [String: Any] = [
            "model": service.model.trimmingCharacters(in: .whitespacesAndNewlines),
            "max_tokens": service.options.maxTokens > 0 ? service.options.maxTokens : 16_000,
            "system": MenuPrompt.instructions,
            "messages": [["role": "user", "content": content]],
        ]
        var outputConfig: [String: Any] = [:]
        if structured { outputConfig["format"] = ["type": "json_schema", "schema": MenuPrompt.jsonSchema] }
        if service.options.effort != .automatic { outputConfig["effort"] = service.options.effort.rawValue }
        if !outputConfig.isEmpty { body["output_config"] = outputConfig }
        if fallbacks { body["fallbacks"] = "default" }
        body.merge(try service.options.extraParameters()) { _, custom in custom }
        return body
    }

    private func anthropic(service: AIService, apiKey: String, request: RecognitionRequest) async throws -> String {
        let url = try anthropicURL(service, path: "messages")
        let wantsFallbacks = service.isOfficialAnthropic && Self.fallbackModels.contains(service.model)
        var structured = true
        var fallbacks = wantsFallbacks
        while true {
            var urlRequest = URLRequest(url: url, timeoutInterval: TimeInterval(max(30, service.options.timeoutSeconds)))
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.setValue(Self.anthropicVersion, forHTTPHeaderField: "anthropic-version")
            if fallbacks { urlRequest.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
            authorize(&urlRequest, auth: service.auth, key: apiKey)
            urlRequest.httpBody = try JSONSerialization.data(withJSONObject: anthropicBody(service: service, request: request, structured: structured, fallbacks: fallbacks))
            do {
                let data = try await send(urlRequest)
                return try Self.anthropicText(from: data)
            } catch AIError.http(400, let detail) where structured || fallbacks {
                // An older model, a proxy or a compatible service that lacks
                // structured outputs or fallbacks: ask again with the prompt alone.
                if fallbacks { fallbacks = false } else { structured = false }
                _ = detail
                continue
            }
        }
    }

    static func anthropicText(from data: Data) throws -> String {
        struct Block: Decodable { let type: String; let text: String? }
        struct Response: Decodable { let content: [Block]?; let stop_reason: String? }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw AIError.invalidResponse }
        let text = (response.content ?? []).filter { $0.type == "text" }.compactMap(\.text).joined()
        if response.stop_reason == "refusal" { throw AIError.refused }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw AIError.emptyResponse }
        if response.stop_reason == "max_tokens", (try? MenuOutput.decode(from: text)) == nil { throw AIError.outputTruncated }
        return text
    }

    private func anthropicURL(_ service: AIService, path: String) throws -> URL {
        let base = try service.endpoint(path: "")
        let trimmed = base.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        // "https://api.anthropic.com" and "https://api.anthropic.com/v1" both work.
        if trimmed.isEmpty {
            var copy = service
            copy.baseURL = base.absoluteString + "/v1"
            return try copy.endpoint(path: path)
        }
        return try service.endpoint(path: path)
    }

    // MARK: OpenAI chat completions

    func openAIBody(service: AIService, request: RecognitionRequest, jsonMode: Bool, optional: Bool) throws -> [String: Any] {
        let model = Self.requestModel(service)
        let userContent: Any
        if let ocr = request.ocrText {
            userContent = MenuPrompt.userText(request.context, ocrText: ocr)
        } else {
            var parts: [[String: Any]] = [["type": "text", "text": MenuPrompt.userText(request.context)]]
            for image in request.images {
                parts.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + image.base64EncodedString()]])
            }
            userContent = parts
        }
        var body: [String: Any] = [
            "model": model,
            "messages": [["role": "system", "content": MenuPrompt.instructions], ["role": "user", "content": userContent]],
            "stream": false,
        ]
        let limit = service.options.maxTokens > 0 ? service.options.maxTokens : (optional ? 16_000 : 8_192)
        let lower = model.lowercased().split(separator: "/").last.map(String.init) ?? ""
        let modernOpenAI = lower.hasPrefix("gpt-5") || ["o1", "o3", "o4"].contains { lower == $0 || lower.hasPrefix($0 + "-") }
        body[modernOpenAI ? "max_completion_tokens" : "max_tokens"] = limit
        if jsonMode { body["response_format"] = ["type": "json_object"] }
        if service.options.effort != .automatic {
            body["reasoning_effort"] = service.options.effort.rawValue
        } else if optional, Self.isGemini(service), lower.hasPrefix("gemini-") {
            // Gemini thinks by default and bills it against max_tokens.
            body["reasoning_effort"] = "low"
        }
        body.merge(try service.options.extraParameters()) { _, custom in custom }
        return body
    }

    private func openAI(service: AIService, apiKey: String, request: RecognitionRequest) async throws -> String {
        let url = try service.endpoint(path: "chat/completions")
        var optional = true
        while true {
            var urlRequest = URLRequest(url: url, timeoutInterval: TimeInterval(max(30, service.options.timeoutSeconds)))
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
            authorize(&urlRequest, auth: service.auth, key: apiKey)
            let jsonMode = service.usesJSONMode && (optional || service.options.jsonMode == .on)
            urlRequest.httpBody = try JSONSerialization.data(withJSONObject: openAIBody(service: service, request: request, jsonMode: jsonMode, optional: optional))
            do {
                let data = try await send(urlRequest)
                return try Self.openAIText(from: data)
            } catch AIError.http(400, _) where optional {
                // Drop JSON mode, the default reasoning level and the large token limit, then retry once.
                optional = false
                continue
            }
        }
    }

    static func openAIText(from data: Data) throws -> String {
        struct Part: Decodable { let text: String? }
        enum Content: Decodable {
            case text(String)
            init(from decoder: any Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let text = try? value.decode(String.self) { self = .text(text) } else { self = .text(try value.decode([Part].self).compactMap(\.text).joined()) }
            }
            var string: String { if case .text(let text) = self { return text }; return "" }
        }
        struct Message: Decodable { let content: Content?; let refusal: String? }
        struct Choice: Decodable { let message: Message?; let finish_reason: String? }
        struct Response: Decodable { let choices: [Choice]? }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw AIError.invalidResponse }
        guard let choice = response.choices?.first else { throw AIError.emptyResponse }
        if choice.finish_reason == "content_filter" || (choice.message?.refusal?.isEmpty == false) { throw AIError.refused }
        let text = choice.message?.content?.string ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw AIError.emptyResponse }
        if choice.finish_reason == "length", (try? MenuOutput.decode(from: text)) == nil { throw AIError.outputTruncated }
        return text
    }

    static func isGemini(_ service: AIService) -> Bool {
        (try? service.endpoint(path: ""))?.host?.lowercased() == "generativelanguage.googleapis.com"
    }

    /// Gemini lists "models/x" but its chat endpoint wants the bare ID.
    static func requestModel(_ service: AIService) -> String {
        let model = service.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return isGemini(service) && model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
    }

    // MARK: Model lists

    @concurrent
    func models(service: AIService, apiKey: String) async throws -> [ModelInfo] {
        var urlRequest: URLRequest
        switch service.style {
        case .anthropic:
            var components = URLComponents(url: try anthropicURL(service, path: "models"), resolvingAgainstBaseURL: false)
            components?.queryItems = [URLQueryItem(name: "limit", value: "1000")]
            guard let url = components?.url else { throw AIError.invalidEndpoint }
            urlRequest = URLRequest(url: url, timeoutInterval: 30)
            urlRequest.setValue(Self.anthropicVersion, forHTTPHeaderField: "anthropic-version")
        case .openAI:
            urlRequest = URLRequest(url: try service.endpoint(path: "models"), timeoutInterval: 30)
        case .appleOnDevice, .applePrivateCloud:
            return []
        }
        urlRequest.httpMethod = "GET"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        authorize(&urlRequest, auth: service.auth, key: apiKey)
        let data = try await send(urlRequest)
        return try Self.parseModels(data, gemini: Self.isGemini(service))
    }

    static func parseModels(_ data: Data, gemini: Bool) throws -> [ModelInfo] {
        struct Leaf: Decodable { let supported: Bool? }
        struct Capabilities: Decodable { let image_input: Leaf? }
        struct Architecture: Decodable { let input_modalities: [String]? }
        struct Entry: Decodable {
            let id: String?
            let name: String?
            let display_name: String?
            let capabilities: Capabilities?
            let architecture: Architecture?
        }
        struct List: Decodable { let data: [Entry]?; let models: [Entry]? }
        guard let list = try? JSONDecoder().decode(List.self, from: data) else { throw AIError.invalidResponse }
        var seen = Set<String>()
        var result: [ModelInfo] = []
        for entry in (list.data ?? list.models ?? []) {
            guard var id = entry.id ?? entry.name, !id.isEmpty, id.count <= 256 else { continue }
            if gemini, id.hasPrefix("models/") { id = String(id.dropFirst(7)) }
            guard seen.insert(id).inserted else { continue }
            let images = entry.capabilities?.image_input?.supported ?? entry.architecture?.input_modalities.map { $0.contains("image") }
            result.append(ModelInfo(id: id, name: entry.display_name ?? id, supportsImages: images))
        }
        guard !result.isEmpty else { throw AIError.invalidResponse }
        return result
    }

    // MARK: Transport

    private func authorize(_ request: inout URLRequest, auth: AuthStyle, key: String) {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        switch auth {
        case .bearer: request.setValue("Bearer " + value, forHTTPHeaderField: "Authorization")
        case .xAPIKey: request.setValue(value, forHTTPHeaderField: "x-api-key")
        case .apiKeyHeader: request.setValue(value, forHTTPHeaderField: "api-key")
        case .none: break
        }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            if let urlError = error as? URLError {
                if urlError.code == .cancelled { throw CancellationError() }
                if urlError.code == .timedOut { throw AIError.timeout }
                throw AIError.transport(urlError.localizedDescription)
            }
            throw AIError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 429 || http.statusCode >= 500,
               let advised = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init), advised > 0 {
                try? await Task.sleep(nanoseconds: UInt64(min(8, advised) * 1_000_000_000))
            }
            throw AIError.http(http.statusCode, Self.errorMessage(data))
        }
        guard data.count <= 8_000_000 else { throw AIError.invalidResponse }
        return data
    }

    /// The provider's own error text, shortened. Never includes request content.
    static func errorMessage(_ data: Data) -> String {
        struct Detail: Decodable { let message: String? }
        struct Envelope: Decodable { let error: Detail?; let message: String? }
        if let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
           let message = envelope.error?.message ?? envelope.message {
            return String(message.prefix(240))
        }
        if let array = try? JSONDecoder().decode([Envelope].self, from: data), let message = array.first?.error?.message {
            return String(message.prefix(240))
        }
        return ""
    }
}

/// Never forward an image, a request body or a key to another host.
final class RejectRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
