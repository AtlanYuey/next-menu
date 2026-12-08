import AppIntents
import SwiftUI
import WidgetKit

enum OutsideOption: String, AppEnum {
    case automatic, nextMeal, nothing

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "用餐时间以外"
    static let caseDisplayRepresentations: [OutsideOption: DisplayRepresentation] = [
        .automatic: "跟随 App 设置",
        .nextMeal: "预告下一顿",
        .nothing: "不显示",
    ]
}

struct MealWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "这顿吃什么"
    static let description = IntentDescription("用餐时间显示这顿的菜，过了就自动换成下一顿。")

    @Parameter(title: "用餐时间以外", default: .automatic)
    var outside: OutsideOption

    init() {}
}

struct DaySlice: Hashable, Sendable, Identifiable {
    var day: DayStamp
    var meals: [MealOccurrence]
    var id: DayStamp { day }
}

struct MealEntry: TimelineEntry, Sendable {
    var date: Date
    var current: MealOccurrence?
    var next: MealOccurrence?
    var outside: OutsideWindowMode
    var showOriginal: Bool
    var hasMenus: Bool
    var days: [DaySlice]
    var theme: ThemeColor = .teal
    var tinted: Bool = true

    /// What the widget shows now, if anything.
    var shown: (occurrence: MealOccurrence, isCurrent: Bool)? {
        if let current { return (current, true) }
        if outside == .nextMeal, let next { return (next, false) }
        return nil
    }

    static var placeholder: MealEntry {
        let calendar = Calendar.menu()
        let today = DayStamp(Date(), calendar: calendar)
        let meal = Meal(kind: .lunch, courses: [
            Course(kind: .starter, dishes: [Dish(original: "Lentejas estofadas", chinese: "炖小扁豆")]),
            Course(kind: .main, dishes: [Dish(original: "Bacalao a la vizcaína", chinese: "比斯开式鳕鱼"), Dish(original: "Lasaña de carne", chinese: "肉酱千层面")]),
            Course(kind: .dessert, dishes: [Dish(original: "Yogur", chinese: "酸奶"), Dish(original: "Fruta", chinese: "水果")]),
        ])
        let window = MealWindow.defaults(.lunch)
        let occurrence = MealOccurrence(day: today, meal: meal, start: window.start.on(today, calendar), depart: window.depart.on(today, calendar),
                                        showFrom: window.showFrom.on(today, calendar), showUntil: window.showUntil.on(today, calendar))
        return MealEntry(date: Date(), current: occurrence, next: nil, outside: .nextMeal, showOriginal: false,
                         hasMenus: true, days: [DaySlice(day: today, meals: [occurrence])])
    }
}

struct MealProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MealEntry { .placeholder }

    func snapshot(for configuration: MealWidgetIntent, in context: Context) async -> MealEntry {
        let entries = Self.entries(configuration: configuration, family: context.family, now: Date())
        if context.isPreview, entries.first?.shown == nil { return .placeholder }
        return entries.first ?? .placeholder
    }

    func timeline(for configuration: MealWidgetIntent, in context: Context) async -> Timeline<MealEntry> {
        let now = Date()
        let entries = Self.entries(configuration: configuration, family: context.family, now: now)
        let refresh = max(entries.last?.date ?? now, now).addingTimeInterval(6 * 3600)
        return Timeline(entries: entries, policy: .after(refresh))
    }

    static func entries(configuration: MealWidgetIntent, family: WidgetFamily, now: Date) -> [MealEntry] {
        let calendar = Calendar.menu()
        let library = SharedStore.loadLibrary()
        let preferences = SharedStore.loadPreferences()
        let timeline = MealTimeline(weeks: library.visible, preferences: preferences, calendar: calendar)
        let outside: OutsideWindowMode = switch configuration.outside {
        case .automatic: family.isAccessory ? preferences.lockScreenOutside : preferences.homeScreenOutside
        case .nextMeal: .nextMeal
        case .nothing: .nothing
        }
        let dayCount = family.dayCount
        return timeline.changeDates(from: now, horizon: 3 * 86_400).map { date in
            let moment = timeline.moment(at: date)
            var slices: [DaySlice] = []
            if dayCount > 0 {
                let today = DayStamp(date, calendar: calendar)
                slices = timeline.upcomingDays(from: today, count: dayCount).map { day in
                    DaySlice(day: day, meals: timeline.meals(on: day).filter { $0.showUntil > date })
                }.filter { !$0.meals.isEmpty }
            }
            return MealEntry(date: date, current: moment.current, next: moment.next, outside: outside,
                             showOriginal: preferences.showOriginal, hasMenus: !timeline.occurrences.isEmpty, days: slices,
                             theme: preferences.theme, tinted: preferences.tintedWidgets)
        }
    }
}

extension WidgetFamily {
    var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: true
        default: false
        }
    }

    /// How many days the large layouts list.
    var dayCount: Int {
        switch self {
        case .systemLarge: 2
        case .systemExtraLarge: 4
        case .systemExtraLargePortrait: 5
        default: 0
        }
    }
}

struct MealWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.meal, intent: MealWidgetIntent.self, provider: MealProvider()) { entry in
            MealWidgetView(entry: entry)
                .widgetURL(URL(string: "\(AppGroup.urlScheme)://today"))
        }
        .configurationDisplayName("这顿吃什么")
        .description("用餐时间显示当前这顿，过了时间自动换成下一顿。")
        .supportedFamilies([
            .accessoryRectangular, .accessoryInline, .accessoryCircular,
            .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .systemExtraLargePortrait,
        ])
    }
}
