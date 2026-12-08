import SwiftUI
import WidgetKit

struct MealWidgetView: View {
    var entry: MealEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private let calendar = Calendar.menu()
    private var color: Color { entry.theme.color }

    var body: some View {
        content
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .containerBackground(for: .widget) { background }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemSmall: small
        case .systemMedium: medium
        case .systemLarge, .systemExtraLarge, .systemExtraLargePortrait: daysView
        default: small
        }
    }

    @ViewBuilder
    private var background: some View {
        if entry.tinted, renderingMode == .fullColor, !family.isAccessory {
            LinearGradient(colors: [color.opacity(0.24), color.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Color.clear
        }
    }

    /// "下一顿", "明天", "周三 12.10", or nothing for the meal being served now.
    private func prefix(_ shown: (occurrence: MealOccurrence, isCurrent: Bool)) -> String? {
        if shown.isCurrent { return nil }
        return DayStamp(entry.date, calendar: calendar) == shown.occurrence.day ? "下一顿" : DayText.relative(shown.occurrence.day, to: entry.date, calendar: calendar)
    }

    // MARK: Lock Screen

    @ViewBuilder
    private var inline: some View {
        if let shown = entry.shown {
            let meal = shown.occurrence.meal
            Label(meal.kind.chinese + " " + meal.compactLines.joined(separator: "、"), systemImage: meal.kind.symbol)
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private var circular: some View {
        if let shown = entry.shown {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: shown.occurrence.meal.kind.symbol).font(.title3)
                    Text(shown.occurrence.start.clock)
                        .font(.caption2.monospacedDigit())
                        .minimumScaleFactor(0.7)
                }
                .widgetAccentable()
            }
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private var rectangular: some View {
        if let shown = entry.shown {
            VStack(alignment: .leading, spacing: 1) {
                MealTitle(kind: shown.occurrence.meal.kind, start: shown.occurrence.start, prefix: prefix(shown))
                    .font(.headline)
                    .widgetAccentable()
                ForEach(Array(lockScreenLines(shown.occurrence.meal).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            EmptyView()
        }
    }

    /// Two lines: every dish on its own when there are only two, otherwise
    /// one line per course.
    private func lockScreenLines(_ meal: Meal) -> [String] {
        let groups = meal.compactGroups
        let dishes = groups.flatMap { $0 }
        if dishes.count <= 2 { return dishes }
        return Array(groups.map { $0.joined(separator: "、") }.prefix(2))
    }

    // MARK: Home Screen

    /// Small: label on the first line, the time large on the second, then the dishes.
    @ViewBuilder
    private var small: some View {
        if let shown = entry.shown {
            let occurrence = shown.occurrence
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: occurrence.meal.kind.symbol)
                    Text([prefix(shown), occurrence.meal.kind.chinese].compactMap { $0 }.joined(separator: " · "))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
                Text(occurrence.start.clock)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                DishGroups(groups: occurrence.meal.compactGroups, maxLines: 4)
                    .font(.footnote)
                    .padding(.top, 2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            emptyState
        }
    }

    @ViewBuilder
    private var medium: some View {
        if let shown = entry.shown {
            let occurrence = shown.occurrence
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    MealTitle(kind: occurrence.meal.kind, start: occurrence.start, prefix: prefix(shown))
                        .font(.headline)
                        .foregroundStyle(color)
                        .widgetAccentable()
                    Spacer(minLength: 8)
                    Text("\(occurrence.depart.clock) 出发")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                CourseRows(meal: occurrence.meal, showOriginal: entry.showOriginal, lineLimit: 1, spacing: 4, choiceSpacing: 1)
                    .font(.footnote)
                Spacer(minLength: 0)
            }
        } else {
            emptyState
        }
    }

    @ViewBuilder
    private var daysView: some View {
        if entry.days.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(entry.days) { slice in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(DayText.relative(slice.day, to: entry.date, calendar: calendar) + "  " + DayText.full(slice.day, calendar: calendar))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        ForEach(slice.meals) { occurrence in
                            VStack(alignment: .leading, spacing: 3) {
                                MealTitle(kind: occurrence.meal.kind, start: occurrence.start,
                                          prefix: entry.current?.id == occurrence.id ? "现在" : nil)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(color)
                                    .widgetAccentable()
                                CourseRows(meal: occurrence.meal, showOriginal: entry.showOriginal, lineLimit: 1, spacing: 2, choiceSpacing: 0)
                                    .font(.caption)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: entry.hasMenus ? "fork.knife" : "camera.viewfinder")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(entry.hasMenus ? "这会儿没有饭" : "还没有菜单")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview(as: .systemSmall) {
    MealWidget()
} timeline: {
    MealEntry.placeholder
}

#Preview(as: .accessoryRectangular) {
    MealWidget()
} timeline: {
    MealEntry.placeholder
}

#Preview(as: .systemMedium) {
    MealWidget()
} timeline: {
    MealEntry.placeholder
}
