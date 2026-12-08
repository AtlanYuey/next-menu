import Foundation

enum AIError: LocalizedError, Equatable, Sendable {
    case invalidEndpoint
    case missingModel
    case missingKey
    case invalidOptions
    case visionUnsupported
    case transport(String)
    case timeout
    case http(Int, String)
    case invalidResponse
    case emptyResponse
    case outputTruncated
    case refused
    case noMenuFound
    case imageTooLarge
    case unavailable(String)
    case allFailed([String])

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: "接口地址不对：需要 https 开头（局域网地址可以用 http），不能带账号密码。"
        case .missingModel: "还没有填写模型名称。"
        case .missingKey: "还没有填写 API 密钥。"
        case .invalidOptions: "附加参数必须是一个 JSON 对象，而且不能覆盖 model、messages 这些由 App 管理的字段。"
        case .visionUnsupported: "这个服务只能处理文字，而本机文字识别没有读到内容。"
        case .transport(let detail): "连不上服务：\(detail)"
        case .timeout: "等待超时，请检查网络后重试。"
        case .http(401, _), .http(403, _): "服务拒绝访问（\(Self.code(self))），请检查 API 密钥和模型权限。"
        case .http(404, _): "接口或模型不存在（404），请检查接口地址和模型名称。"
        case .http(429, _): "请求太频繁或额度用完了（429）。"
        case .http(let status, let detail): detail.isEmpty ? "服务返回错误 \(status)。" : "服务返回错误 \(status)：\(detail)"
        case .invalidResponse: "模型没有按要求返回菜单数据。"
        case .emptyResponse: "模型没有返回内容，请确认它支持图片输入。"
        case .outputTruncated: "模型的输出被截断了，可以在附加参数里调大输出长度。"
        case .refused: "模型拒绝处理这张图片。"
        case .noMenuFound: "图里没有找到菜单，请重新拍一张更清楚的。"
        case .imageTooLarge: "图片太大了。"
        case .unavailable(let reason): reason
        case .allFailed(let reasons): "所有服务都失败了：\n" + reasons.joined(separator: "\n")
        }
    }

    private static func code(_ error: AIError) -> String {
        if case .http(let status, _) = error { return String(status) }
        return ""
    }

    /// Errors worth one more attempt with the same service.
    var isRetryable: Bool {
        switch self {
        case .transport, .timeout: true
        case .http(let status, _): [408, 409, 429, 500, 502, 503, 504, 529].contains(status)
        default: false
        }
    }
}
