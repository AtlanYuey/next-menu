import Foundation

enum MealKind: String, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case breakfast, lunch, dinner

    var id: String { rawValue }

    var chinese: String {
        switch self {
        case .breakfast: "早餐"
        case .lunch: "午餐"
        case .dinner: "晚餐"
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        }
    }

    private var order: Int {
        switch self {
        case .breakfast: 0
        case .lunch: 1
        case .dinner: 2
        }
    }

    static func < (lhs: MealKind, rhs: MealKind) -> Bool { lhs.order < rhs.order }

    init?(loose value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "es"))
        switch text {
        case "breakfast", "desayuno", "早餐", "早饭": self = .breakfast
        case "lunch", "comida", "almuerzo", "午餐", "午饭", "中餐": self = .lunch
        case "dinner", "cena", "supper", "晚餐", "晚饭": self = .dinner
        default: return nil
        }
    }
}

enum CourseKind: String, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case starter, main, dessert, side, other

    var id: String { rawValue }

    var chinese: String {
        switch self {
        case .starter: "前菜"
        case .main: "主菜"
        case .dessert: "甜点"
        case .side: "配菜"
        case .other: "其他"
        }
    }

    private var order: Int {
        switch self {
        case .starter: 0
        case .main: 1
        case .side: 2
        case .dessert: 3
        case .other: 4
        }
    }

    static func < (lhs: CourseKind, rhs: CourseKind) -> Bool { lhs.order < rhs.order }

    init?(loose value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "es"))
        switch text {
        case "starter", "first", "primero", "primer plato", "entrante", "first course", "前菜", "头盘": self = .starter
        case "main", "second", "segundo", "segundo plato", "plato principal", "main course", "主菜": self = .main
        case "dessert", "postre", "甜点", "甜品": self = .dessert
        case "side", "guarnicion", "acompanamiento", "配菜": self = .side
        case "other", "otro", "其他": self = .other
        default: return nil
        }
    }
}

struct Dish: Codable, Hashable, Sendable, Identifiable {
    var id: UUID = UUID()
    /// As printed on the menu (usually Spanish).
    var original: String
    /// Simplified Chinese.
    var chinese: String

    var display: String {
        let text = chinese.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? original : text
    }

    var isEmpty: Bool {
        original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && chinese.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct Course: Codable, Hashable, Sendable, Identifiable {
    var id: UUID = UUID()
    var kind: CourseKind
    /// The heading printed on the menu, if any.
    var label: String = ""
    /// Two or more entries mean a choice ("A o B").
    var dishes: [Dish]

    var title: String { kind.chinese }

    /// Alternatives read as "A 或 B"; on screen each one gets its own line.
    var summary: String {
        dishes.map(\.display).joined(separator: " 或 ")
    }
}

struct Meal: Codable, Hashable, Sendable, Identifiable {
    var id: UUID = UUID()
    var kind: MealKind
    var served: Bool = true
    var note: String = ""
    var courses: [Course]

    var hasDishes: Bool {
        served && courses.contains { course in course.dishes.contains { !$0.isEmpty } }
    }

    func courses(_ kind: CourseKind) -> [Course] {
        courses.filter { $0.kind == kind }
    }

    /// Courses in display order with empty ones removed.
    var orderedCourses: [Course] {
        courses.filter { !$0.dishes.isEmpty }.sorted { $0.kind < $1.kind }
    }

    /// Dishes for compact places, one group per course (starter first, then
    /// the main options), one entry per alternative.
    var compactGroups: [[String]] {
        let groups = (courses(.starter) + courses(.main))
            .map { $0.dishes.map(\.display).filter { !$0.isEmpty } }
            .filter { !$0.isEmpty }
        if !groups.isEmpty { return groups }
        return orderedCourses.map { $0.dishes.map(\.display) }.filter { !$0.isEmpty }
    }

    /// Every dish of `compactGroups`, one per line.
    var compactLines: [String] { compactGroups.flatMap { $0 } }
}

struct DayMenu: Codable, Hashable, Sendable, Identifiable {
    var date: DayStamp
    var meals: [Meal]

    var id: DayStamp { date }

    func meal(_ kind: MealKind) -> Meal? {
        meals.first { $0.kind == kind }
    }

    var servedMeals: [Meal] {
        meals.filter(\.hasDishes).sorted { $0.kind < $1.kind }
    }
}

struct WeekMenu: Codable, Hashable, Sendable, Identifiable {
    var id: UUID = UUID()
    /// Always a Monday.
    var weekStart: DayStamp
    var days: [DayMenu]
    var updatedAt: Date = Date()
    /// Marks a week the user chose to skip (no menu expected).
    var skipped: Bool = false
    /// A deletion that still has to reach other devices.
    var deleted: Bool = false
    /// Which engine produced the menu.
    var source: String = ""

    var isEmptyMenu: Bool {
        !days.contains { !$0.servedMeals.isEmpty }
    }

    /// The week counts as received: it has dishes or was skipped on purpose.
    var coversWeek: Bool {
        !deleted && (skipped || !isEmptyMenu)
    }

    func day(_ date: DayStamp) -> DayMenu? {
        days.first { $0.date == date }
    }

    /// "12.07–12.11": Monday to the last day with meals (Friday unless told otherwise).
    func rangeLabel(_ calendar: Calendar, through last: Weekday = .friday) -> String {
        "\(weekStart.shortLabel)–\(weekStart.adding(days: last.rawValue - 1, calendar: calendar).shortLabel)"
    }

    /// Sorts days and meals, drops empty dishes and courses.
    func normalized() -> WeekMenu {
        var copy = self
        copy.days = days.map { day in
            var day = day
            day.meals = day.meals.map { meal in
                var meal = meal
                meal.courses = meal.courses.compactMap { course in
                    var course = course
                    course.dishes = course.dishes.compactMap { dish in
                        var dish = dish
                        dish.original = dish.original.trimmingCharacters(in: .whitespacesAndNewlines)
                        dish.chinese = dish.chinese.trimmingCharacters(in: .whitespacesAndNewlines)
                        return dish.isEmpty ? nil : dish
                    }
                    return course.dishes.isEmpty ? nil : course
                }
                .sorted { $0.kind < $1.kind }
                return meal
            }
            .sorted { $0.kind < $1.kind }
            return day
        }
        .sorted { $0.date < $1.date }
        return copy
    }
}
