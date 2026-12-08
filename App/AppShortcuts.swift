import AppIntents
import Foundation

/// "这顿吃什么" for Siri, Shortcuts and Spotlight.
struct CurrentMealIntent: AppIntent {
    static let title: LocalizedStringResource = "这顿吃什么"
    static let description = IntentDescription("说出当前或下一顿的菜。")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let model = AppModel.shared
        let now = Date()
        let moment = model.timeline.moment(at: now)
        guard let occurrence = moment.current ?? moment.next else {
            return .result(value: "", dialog: "还没有接下来的菜单。")
        }
        let when = moment.current != nil ? "现在" : DayText.relative(occurrence.day, to: now, calendar: model.calendar)
        let text = "\(when)\(occurrence.meal.kind.chinese)：" + occurrence.meal.orderedCourses.map { "\($0.title)\($0.summary)" }.joined(separator: "；")
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

struct MenuShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ScanMenuIntent(), phrases: [
            "用\(.applicationName)拍菜单",
            "\(.applicationName)拍菜单",
        ], shortTitle: "拍菜单", systemImageName: "camera.viewfinder")
        AppShortcut(intent: CurrentMealIntent(), phrases: [
            "\(.applicationName)这顿吃什么",
            "用\(.applicationName)看看吃什么",
        ], shortTitle: "这顿吃什么", systemImageName: "fork.knife")
        AppShortcut(intent: SkipNextMealIntent(), phrases: [
            "\(.applicationName)下一顿不去了",
            "用\(.applicationName)跳过下一顿",
        ], shortTitle: "下一顿不去了", systemImageName: "fork.knife.circle")
    }
}
