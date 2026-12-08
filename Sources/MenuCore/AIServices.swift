import Foundation

/// The wire protocol a service speaks.
enum APIStyle: String, Codable, Sendable, CaseIterable {
    /// Anthropic Messages API.
    case anthropic
    /// OpenAI chat completions and the many services compatible with it.
    case openAI
    /// Apple Foundation Models on this device.
    case appleOnDevice
    /// Apple Foundation Models on Private Cloud Compute.
    case applePrivateCloud

    var isApple: Bool { self == .appleOnDevice || self == .applePrivateCloud }
}

/// How the API key travels.
enum AuthStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case bearer, xAPIKey, apiKeyHeader, none
    var id: String { rawValue }
    var name: String {
        switch self {
        case .bearer: "Authorization: Bearer"
        case .xAPIKey: "x-api-key"
        case .apiKeyHeader: "api-key"
        case .none: "不需要密钥"
        }
    }
}

enum ProviderPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case appleOnDevice, applePrivateCloud
    case anthropic, openAI, gemini, openRouter, xAI, mistral, groq, together, fireworks, azureOpenAI
    case qwen, qwenIntl, doubao, zhipu, zai, moonshot, moonshotIntl, siliconFlow, stepFun, miniMax, hunyuan, qianfan, deepSeek
    case customOpenAI, customAnthropic

    var id: String { rawValue }

    enum Group: String, CaseIterable, Sendable {
        case apple = "Apple 智能（免密钥）"
        case global = "国际服务"
        case china = "国内服务"
        case custom = "自定义兼容接口"
    }

    var group: Group {
        switch self {
        case .appleOnDevice, .applePrivateCloud: .apple
        case .anthropic, .openAI, .gemini, .openRouter, .xAI, .mistral, .groq, .together, .fireworks, .azureOpenAI: .global
        case .qwen, .qwenIntl, .doubao, .zhipu, .zai, .moonshot, .moonshotIntl, .siliconFlow, .stepFun, .miniMax, .hunyuan, .qianfan, .deepSeek: .china
        case .customOpenAI, .customAnthropic: .custom
        }
    }

    var name: String {
        switch self {
        case .appleOnDevice: "Apple 本机模型"
        case .applePrivateCloud: "Apple 私有云计算"
        case .anthropic: "Claude (Anthropic)"
        case .openAI: "OpenAI"
        case .gemini: "Google Gemini"
        case .openRouter: "OpenRouter"
        case .xAI: "xAI Grok"
        case .mistral: "Mistral"
        case .groq: "Groq"
        case .together: "Together AI"
        case .fireworks: "Fireworks AI"
        case .azureOpenAI: "Azure OpenAI"
        case .qwen: "通义千问（阿里云百炼）"
        case .qwenIntl: "通义千问（国际站）"
        case .doubao: "豆包（火山方舟）"
        case .zhipu: "智谱 GLM"
        case .zai: "Z.ai（智谱国际）"
        case .moonshot: "Kimi（月之暗面）"
        case .moonshotIntl: "Kimi（国际站）"
        case .siliconFlow: "硅基流动"
        case .stepFun: "阶跃星辰"
        case .miniMax: "MiniMax"
        case .hunyuan: "腾讯混元"
        case .qianfan: "百度千帆"
        case .deepSeek: "DeepSeek"
        case .customOpenAI: "OpenAI 兼容接口"
        case .customAnthropic: "Anthropic 兼容接口"
        }
    }

    var style: APIStyle {
        switch self {
        case .appleOnDevice: .appleOnDevice
        case .applePrivateCloud: .applePrivateCloud
        case .anthropic, .customAnthropic: .anthropic
        default: .openAI
        }
    }

    var auth: AuthStyle {
        switch self {
        case .appleOnDevice, .applePrivateCloud: .none
        case .anthropic, .customAnthropic: .xAPIKey
        case .azureOpenAI: .apiKeyHeader
        default: .bearer
        }
    }

    var baseURL: String {
        switch self {
        case .appleOnDevice, .applePrivateCloud: ""
        case .anthropic, .customAnthropic: "https://api.anthropic.com/v1"
        case .openAI, .customOpenAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openRouter: "https://openrouter.ai/api/v1"
        case .xAI: "https://api.x.ai/v1"
        case .mistral: "https://api.mistral.ai/v1"
        case .groq: "https://api.groq.com/openai/v1"
        case .together: "https://api.together.xyz/v1"
        case .fireworks: "https://api.fireworks.ai/inference/v1"
        case .azureOpenAI: "https://你的资源名.openai.azure.com/openai/v1"
        case .qwen: "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .qwenIntl: "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"
        case .doubao: "https://ark.cn-beijing.volces.com/api/v3"
        case .zhipu: "https://open.bigmodel.cn/api/paas/v4"
        case .zai: "https://api.z.ai/api/paas/v4"
        case .moonshot: "https://api.moonshot.cn/v1"
        case .moonshotIntl: "https://api.moonshot.ai/v1"
        case .siliconFlow: "https://api.siliconflow.cn/v1"
        case .stepFun: "https://api.stepfun.com/v1"
        case .miniMax: "https://api.minimax.io/v1"
        case .hunyuan: "https://api.hunyuan.cloud.tencent.com/v1"
        case .qianfan: "https://qianfan.baidubce.com/v2"
        case .deepSeek: "https://api.deepseek.com/v1"
        }
    }

    /// A model that works out of the box, when one is known to be stable.
    var defaultModel: String {
        switch self {
        case .anthropic: "claude-opus-5-5"
        default: ""
        }
    }

    /// Shown as a hint; model names change often, so fetch the list instead.
    var modelHint: String {
        switch self {
        case .anthropic, .customAnthropic: "claude-opus-5-5"
        case .openAI, .customOpenAI, .azureOpenAI: "带视觉能力的 GPT 模型"
        case .gemini: "gemini-…-flash / pro"
        case .openRouter: "厂商/模型，例如 anthropic/…"
        case .qwen, .qwenIntl: "qwen-vl-… / qwen3-vl-…"
        case .doubao: "doubao-…-vision 或接入点 ID"
        case .zhipu, .zai: "glm-…v"
        case .moonshot, .moonshotIntl: "kimi-…-vision"
        case .deepSeek: "deepseek-chat（纯文本）"
        default: "支持图片输入的模型"
        }
    }

    /// Text-only services read the menu through on-device OCR first.
    var supportsVision: Bool {
        self != .deepSeek
    }

    var needsKey: Bool { auth != .none }

    /// Official OpenAI and Gemini document JSON mode on chat completions.
    var supportsJSONMode: Bool {
        [.openAI, .gemini, .azureOpenAI, .qwen, .qwenIntl, .deepSeek, .moonshot, .moonshotIntl, .zhipu, .zai, .mistral, .xAI].contains(self)
    }
}

enum ReasoningEffort: String, Codable, Sendable, CaseIterable, Identifiable {
    case automatic, low, medium, high
    var id: String { rawValue }
    var name: String {
        switch self {
        case .automatic: "模型默认"
        case .low: "低"
        case .medium: "中"
        case .high: "高"
        }
    }
}

enum JSONModeSetting: String, Codable, Sendable, CaseIterable, Identifiable {
    case automatic, on, off
    var id: String { rawValue }
    var name: String {
        switch self {
        case .automatic: "自动"
        case .on: "开"
        case .off: "关"
        }
    }
}

struct RequestOptions: Codable, Hashable, Sendable {
    var effort: ReasoningEffort = .automatic
    var jsonMode: JSONModeSetting = .automatic
    /// 0 means the app default.
    var maxTokens: Int = 0
    var timeoutSeconds: Int = 120
    /// Extra top-level fields merged into the request body.
    var extraBody: String = ""

    static let reservedKeys: Set<String> = ["model", "messages", "system", "stream", "n", "tools", "tool_choice", "functions", "function_call"]

    func extraParameters() throws -> [String: Any] {
        let text = extraBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [:] }
        guard text.utf8.count <= 16_384,
              let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw AIError.invalidOptions
        }
        guard object.keys.allSatisfy({ !Self.reservedKeys.contains($0.lowercased()) }) else { throw AIError.invalidOptions }
        return object
    }

    init() {}

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        effort = (try? values.decode(ReasoningEffort.self, forKey: .effort)) ?? .automatic
        jsonMode = (try? values.decode(JSONModeSetting.self, forKey: .jsonMode)) ?? .automatic
        maxTokens = (try? values.decode(Int.self, forKey: .maxTokens)) ?? 0
        timeoutSeconds = (try? values.decode(Int.self, forKey: .timeoutSeconds)) ?? 120
        extraBody = (try? values.decode(String.self, forKey: .extraBody)) ?? ""
    }
}

/// A saved engine. API keys never live here; they stay in the Keychain.
struct AIService: Codable, Hashable, Sendable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var preset: ProviderPreset
    var baseURL: String
    var model: String
    var auth: AuthStyle
    var supportsVision: Bool
    var enabled: Bool = true
    var options: RequestOptions = RequestOptions()

    init(preset: ProviderPreset) {
        self.name = preset.name
        self.preset = preset
        self.baseURL = preset.baseURL
        self.model = preset.defaultModel
        self.auth = preset.auth
        self.supportsVision = preset.supportsVision
    }

    var style: APIStyle { preset.style }

    var displayModel: String {
        switch style {
        case .appleOnDevice: "本机 · 离线 · 免费"
        case .applePrivateCloud: "私有云计算 · 每日额度"
        default: model.isEmpty ? "未选择模型" : model
        }
    }

    func validate() throws {
        if style.isApple { return }
        _ = try endpoint(path: "")
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIError.missingModel }
        _ = try options.extraParameters()
    }

    /// HTTPS only, except plain HTTP to hosts on the local network.
    func endpoint(path: String) throws -> URL {
        var text = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil, components.fragment == nil else {
            throw AIError.invalidEndpoint
        }
        guard scheme == "https" || (scheme == "http" && Self.isLocalHost(host)) else { throw AIError.invalidEndpoint }
        if !path.isEmpty {
            let base = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let suffix = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if base.hasSuffix(suffix) {
                components.path = "/" + base
            } else {
                components.path = "/" + [base, suffix].filter { !$0.isEmpty }.joined(separator: "/")
            }
        }
        guard let url = components.url else { throw AIError.invalidEndpoint }
        return url
    }

    static func isLocalHost(_ host: String) -> Bool {
        let value = host.lowercased()
        if value == "localhost" || value.hasSuffix(".local") || value.hasSuffix(".lan") || value.hasSuffix(".home.arpa") { return true }
        let parts = value.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168): return true
        case (172, let second): return (16...31).contains(second)
        case (100, let second): return (64...127).contains(second)
        default: return false
        }
    }

    var isOfficialAnthropic: Bool {
        (try? endpoint(path: ""))?.host?.lowercased() == "api.anthropic.com"
    }

    var usesJSONMode: Bool {
        switch options.jsonMode {
        case .on: true
        case .off: false
        case .automatic: preset.supportsJSONMode
        }
    }
}

/// Saved services in the order they are tried.
struct ServiceCatalog: Codable, Hashable, Sendable {
    var services: [AIService] = []
    var updatedAt: Date = Date(timeIntervalSince1970: 0)

    var chain: [AIService] { services.filter(\.enabled) }

    static var starter: ServiceCatalog {
        var catalog = ServiceCatalog()
        catalog.services = [AIService(preset: .anthropic), AIService(preset: .appleOnDevice)]
        return catalog
    }

    init() {}

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Unknown presets from a newer version are dropped instead of failing everything.
        struct Lenient: Decodable {
            let service: AIService?
            init(from decoder: any Decoder) throws { service = try? AIService(from: decoder) }
        }
        services = (try values.decodeIfPresent([Lenient].self, forKey: .services) ?? []).compactMap(\.service)
        updatedAt = (try? values.decode(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 0)
    }
}
