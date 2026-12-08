import SwiftUI

extension MealKind {
    var tint: Color {
        switch self {
        case .breakfast: Color(red: 0.95, green: 0.68, blue: 0.20)
        case .lunch: Color(red: 0.96, green: 0.45, blue: 0.22)
        case .dinner: Color(red: 0.36, green: 0.38, blue: 0.86)
        }
    }
}

enum DayText {
    /// "今天", "明天", or "周三 12.09".
    static func relative(_ day: DayStamp, to now: Date, calendar: Calendar) -> String {
        let today = DayStamp(now, calendar: calendar)
        switch today.days(until: day, calendar: calendar) {
        case 0: return "今天"
        case 1: return "明天"
        case -1: return "昨天"
        default: return "\(day.weekday(calendar).chinese) \(day.shortLabel)"
        }
    }

    static func full(_ day: DayStamp, calendar: Calendar) -> String {
        "\(day.shortLabel) \(day.weekday(calendar).chinese)"
    }
}

extension Dish {
    func text(showOriginal: Bool) -> String {
        guard showOriginal, !original.isEmpty, original != display else { return display }
        return "\(display)（\(original)）"
    }
}

/// Courses of one meal as labelled rows.
struct CourseRows: View {
    var meal: Meal
    var showOriginal: Bool = false
    var lineLimit: Int? = nil
    var spacing: CGFloat = 4
    var titleWidth: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(meal.orderedCourses) { course in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(course.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: titleWidth, alignment: .leading)
                    Text(course.dishes.map { $0.text(showOriginal: showOriginal) }.joined(separator: " / "))
                        .lineLimit(lineLimit)
                        .fixedSize(horizontal: false, vertical: lineLimit == nil)
                }
            }
            if !meal.note.isEmpty {
                Text(meal.note).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// "午餐 · 13:00" with the meal's symbol.
struct MealTitle: View {
    var kind: MealKind
    var start: Date
    var prefix: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: kind.symbol)
            if let prefix { Text(prefix) }
            Text(kind.chinese)
            Text(start, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
