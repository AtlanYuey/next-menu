import Foundation
import FoundationModels
import Observation
import UIKit
import Vision

// MARK: Images

enum ImagePrep {
    /// JPEG data no larger than `maxSide` pixels on the long edge.
    @concurrent
    static func jpegs(from images: [UIImage], maxSide: CGFloat = 2048) async -> [Data] {
        images.compactMap { image in
            let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
            let factor = min(1, maxSide / max(pixels.width, pixels.height, 1))
            let target = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let scaled = UIGraphicsImageRenderer(size: target, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
            return scaled.jpegData(compressionQuality: 0.82)
        }
    }
}

// MARK: On-device OCR for text-only services

enum MenuOCR {
    /// Table rows on separate lines, cells joined by " | ".
    @concurrent
    static func text(from jpegs: [Data]) async -> String {
        var pages: [String] = []
        for (index, data) in jpegs.enumerated() {
            var lines: [String] = []
            if let observation = try? await RecognizeDocumentsRequest().perform(on: data).first {
                for table in observation.document.tables {
                    for row in table.rows {
                        let cells = row.map { $0.content.text.transcript.replacingOccurrences(of: "\n", with: " ") }
                        lines.append(cells.joined(separator: " | "))
                    }
                }
                if lines.isEmpty {
                    lines = observation.document.text.transcript.components(separatedBy: .newlines)
                }
            }
            if lines.joined().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                var request = RecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = [Locale.Language(identifier: "es-ES")]
                if let observations = try? await request.perform(on: data) {
                    lines = observations.compactMap { $0.topCandidates(1).first?.string }
                }
            }
            let text = lines.joined(separator: "\n")
            pages.append(jpegs.count > 1 ? "[photo \(index + 1)]\n\(text)" : text)
        }
        return pages.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: Apple Intelligence

@Generable(description: "A weekly canteen menu with Chinese translations")
struct GeneratedMenu {
    @Guide(description: "false when the image shows no menu")
    var foundMenu: Bool
    @Guide(description: "Monday of the menu's week as YYYY-MM-DD, or an empty string")
    var weekStart: String
    var days: [GeneratedDay]
}

@Generable
struct GeneratedDay {
    var weekday: GeneratedWeekday
    @Guide(description: "YYYY-MM-DD when printed, else an empty string")
    var date: String
    var meals: [GeneratedMeal]
}

@Generable
enum GeneratedWeekday {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday
}

@Generable
struct GeneratedMeal {
    var meal: GeneratedMealKind
    @Guide(description: "false when this meal is closed or not served")
    var served: Bool
    var courses: [GeneratedCourse]
}

@Generable
enum GeneratedMealKind {
    case breakfast, lunch, dinner
}

@Generable
struct GeneratedCourse {
    var course: GeneratedCourseKind
    var dishes: [GeneratedDish]
}

@Generable
enum GeneratedCourseKind {
    case starter, main, dessert, side, other
}

@Generable
struct GeneratedDish {
    @Guide(description: "Dish name as printed, Spanish, sentence case")
    var es: String
    @Guide(description: "Short Simplified Chinese dish name")
    var zh: String
}

extension GeneratedMenu {
    var output: MenuOutput {
        MenuOutput(
            foundMenu: foundMenu,
            weekStart: DayStamp(weekStart),
            days: days.map { day in
                MenuOutput.DayItem(weekday: day.weekday.value, date: DayStamp(day.date), meals: day.meals.map { meal in
                    MenuOutput.MealItem(meal: meal.meal.value, served: meal.served, note: "", courses: meal.courses.map { course in
                        MenuOutput.CourseItem(course: course.course.value, label: "", dishes: course.dishes.map {
                            MenuOutput.DishItem(es: $0.es, zh: $0.zh)
                        })
                    })
                })
            },
            warnings: [])
    }
}

extension GeneratedWeekday {
    var value: Weekday {
        switch self {
        case .monday: .monday
        case .tuesday: .tuesday
        case .wednesday: .wednesday
        case .thursday: .thursday
        case .friday: .friday
        case .saturday: .saturday
        case .sunday: .sunday
        }
    }
}

extension GeneratedMealKind {
    var value: MealKind {
        switch self {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        }
    }
}

extension GeneratedCourseKind {
    var value: CourseKind {
        switch self {
        case .starter: .starter
        case .main: .main
        case .dessert: .dessert
        case .side: .side
        case .other: .other
        }
    }
}

/// Private Cloud Compute needs an entitlement Apple grants per app. Without it
/// the first prompt crashes the app, so the engine stays off unless the
/// installed provisioning profile carries it.
enum PrivateCloudAccess {
    static let entitlement = "com.apple.developer.private-cloud-compute"

    static let isEntitled: Bool = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let value = entitlements[entitlement] else { return false }
        if let flag = value as? Bool { return flag }
        if let list = value as? [Any] { return !list.isEmpty }
        return true
    }()
}

enum AppleEngine {
    enum Kind: Sendable { case onDevice, privateCloud }

    /// A line for the settings screen.
    static func status(_ kind: Kind) -> String {
        switch kind {
        case .onDevice:
            switch SystemLanguageModel.default.availability {
            case .available: return "可用 · 离线运行"
            case .unavailable(.deviceNotEligible): return "这台设备不支持 Apple 智能"
            case .unavailable(.appleIntelligenceNotEnabled): return "请先在设置里打开 Apple 智能"
            case .unavailable(.modelNotReady): return "模型还在下载，稍后再试"
            @unknown default: return "暂不可用"
            }
        case .privateCloud:
            guard PrivateCloudAccess.isEntitled else { return "需要 Apple 批准的私有云计算权限，当前签名没有" }
            let model = PrivateCloudComputeLanguageModel()
            guard model.isAvailable else { return "暂不可用（设备或系统未就绪）" }
            return model.quotaUsage.isLimitReached ? "今天的额度已用完" : "可用 · 每日额度"
        }
    }

    static func isUsable(_ kind: Kind) -> Bool {
        switch kind {
        case .onDevice: SystemLanguageModel.default.isAvailable
        case .privateCloud: PrivateCloudAccess.isEntitled
        }
    }

    /// Each photo gets its own session, which keeps the small on-device context
    /// window enough; the days are merged afterwards.
    @concurrent
    static func recognize(_ jpegs: [Data], context: RecognitionContext, kind: Kind) async throws -> MenuOutput {
        let images = jpegs.compactMap { UIImage(data: $0)?.cgImage }
        guard !images.isEmpty else { throw AIError.noMenuFound }
        var days: [MenuOutput.DayItem] = []
        var weekStart: DayStamp?
        for image in images {
            try Task.checkCancellation()
            let session = try makeSession(kind)
            do {
                let response = try await session.respond(generating: GeneratedMenu.self, options: GenerationOptions(samplingMode: .greedy)) {
                    MenuPrompt.userText(context)
                    Attachment(image).label("menu")
                }
                let output = response.content.output
                if output.foundMenu {
                    days += output.days
                    weekStart = weekStart ?? output.weekStart
                }
            } catch let error as LanguageModelError {
                throw map(error)
            }
        }
        guard !days.isEmpty else { throw AIError.noMenuFound }
        return MenuOutput(foundMenu: true, weekStart: weekStart, days: days, warnings: [])
    }

    private static func makeSession(_ kind: Kind) throws -> LanguageModelSession {
        var tools: [any Tool] = []
        #if !targetEnvironment(simulator)
        tools.append(OCRTool())
        #endif
        switch kind {
        case .onDevice:
            let model = SystemLanguageModel.default
            guard model.isAvailable else { throw AIError.unavailable(status(.onDevice)) }
            return session(model, tools: tools, instructions: MenuPrompt.compactInstructions)
        case .privateCloud:
            guard PrivateCloudAccess.isEntitled else { throw AIError.unavailable(status(.privateCloud)) }
            let model = PrivateCloudComputeLanguageModel()
            guard model.isAvailable else { throw AIError.unavailable("私有云计算暂不可用") }
            guard !model.quotaUsage.isLimitReached else { throw AIError.unavailable("今天的私有云计算额度已用完") }
            return session(model, tools: tools, instructions: MenuPrompt.instructions)
        }
    }

    /// One path for both models, through the generic initializer.
    private static func session(_ model: some LanguageModel, tools: [any Tool], instructions: String) -> LanguageModelSession {
        LanguageModelSession(model: model, tools: tools) { instructions }
    }

    private static func map(_ error: LanguageModelError) -> AIError {
        switch error {
        case .guardrailViolation, .refusal: .refused
        case .contextSizeExceeded: .unavailable("照片内容超出了模型能处理的长度")
        case .rateLimited: .unavailable("请求太频繁，稍后再试")
        case .timeout: .timeout
        default: .unavailable(error.localizedDescription)
        }
    }
}

// MARK: The fallback chain

@Observable @MainActor
final class RecognitionRun {
    struct Line: Identifiable {
        let id = UUID()
        var text: String
        var failed: Bool
    }

    enum Phase {
        case idle
        case running(String)
        case done(WeekMenu, warnings: [String])
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var lines: [Line] = []
    @ObservationIgnored private var task: Task<Void, Never>?

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    func start(images: [UIImage], services: [AIService]) {
        cancel()
        lines = []
        phase = .running("准备照片…")
        task = Task { await run(images: images, services: services) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        if isRunning { phase = .idle }
    }

    func reset() {
        cancel()
        phase = .idle
        lines = []
    }

    private func note(_ text: String, failed: Bool = false) {
        lines.append(Line(text: text, failed: failed))
    }

    private func run(images: [UIImage], services: [AIService]) async {
        guard !services.isEmpty else {
            phase = .failed("没有启用的识别服务，请先在设置里添加一个。")
            return
        }
        let jpegs = await ImagePrep.jpegs(from: images)
        guard !jpegs.isEmpty else {
            phase = .failed("照片读取失败。")
            return
        }
        let calendar = Calendar.menu()
        let context = RecognitionContext(now: Date(), calendar: calendar, imageCount: jpegs.count)
        var ocrText: String?
        var failures: [String] = []
        for service in services {
            if Task.isCancelled { return }
            phase = .running("正在用 \(service.name) 识别…")
            note("→ \(service.name)（\(service.displayModel)）")
            do {
                let output: MenuOutput
                switch service.style {
                case .appleOnDevice:
                    output = try await AppleEngine.recognize(jpegs, context: context, kind: .onDevice)
                case .applePrivateCloud:
                    output = try await AppleEngine.recognize(jpegs, context: context, kind: .privateCloud)
                case .anthropic, .openAI:
                    var request = RecognitionRequest(images: jpegs, ocrText: nil, context: context)
                    if !service.supportsVision {
                        if ocrText == nil {
                            phase = .running("先在本机读出菜单文字…")
                            ocrText = await MenuOCR.text(from: jpegs)
                            note("本机文字识别：\(ocrText?.count ?? 0) 个字符")
                        }
                        guard let ocrText, !ocrText.isEmpty else { throw AIError.noMenuFound }
                        request.images = []
                        request.ocrText = ocrText
                        phase = .running("正在用 \(service.name) 整理和翻译…")
                    }
                    let key = service.auth == .none ? "" : (KeychainStore.key(for: service.id) ?? "")
                    output = try await HTTPMenuClient().recognize(service: service, apiKey: key, request: request)
                }
                let week = try output.weekMenu(context: context, calendar: calendar, source: service.name)
                if Task.isCancelled { return }
                note("✓ \(service.name) 识别完成")
                phase = .done(week, warnings: output.warnings)
                return
            } catch is CancellationError {
                return
            } catch {
                let message = (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
                note("✗ \(service.name)：\(message)", failed: true)
                failures.append("\(service.name)：\(message)")
            }
        }
        phase = .failed(AIError.allFailed(failures).localizedDescription)
    }
}
