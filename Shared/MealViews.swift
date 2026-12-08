import SwiftUI

extension ThemeColor {
    var color: Color {
        switch self {
        case .teal: .teal
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .brown: .brown
        case .graphite: .gray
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

/// "午餐 13:05" with the meal's symbol, on one line however narrow.
struct MealTitle: View {
    var kind: MealKind
    var start: Date
    var prefix: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: kind.symbol)
            Text([prefix, kind.chinese].compactMap { $0 }.joined(separator: " · "))
                .layoutPriority(1)
            Text(start, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

extension Date {
    /// "13:05", 24-hour.
    var clock: String {
        formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }
}
