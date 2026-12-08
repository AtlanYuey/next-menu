import SwiftUI
import WidgetKit

struct MealWidgetView: View {
    var entry: MealEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private let calendar = Calendar.menu()

    var body: some View {
        content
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
        if let shown = entry.shown, renderingMode == .fullColor, !family.isAccessory {
            LinearGradient(colors: [shown.occurrence.meal.kind.tint.opacity(0.28), shown.occurrence.meal.kind.tint.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Color.clear
        }
    }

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
                    Text(shown.occurrence.start, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.caption2.monospacedDigit())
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
                ForEach(Array(shown.occurrence.meal.compactLines.prefix(2).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            EmptyView()
        }
    }

    // MARK: Home Screen

    @ViewBuilder
    private var small: some View {
        if let shown = entry.shown {
            VStack(alignment: .leading, spacing: 6) {
                MealTitle(kind: shown.occurrence.meal.kind, start: shown.occurrence.start, prefix: prefix(shown))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(shown.occurrence.meal.kind.tint)
                    .widgetAccentable()
                ForEach(Array(shown.occurrence.meal.compactLines.prefix(3).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.footnote).lineLimit(2)
                }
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
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    MealTitle(kind: shown.occurrence.meal.kind, start: shown.occurrence.start, prefix: prefix(shown))
                        .font(.headline)
                        .foregroundStyle(shown.occurrence.meal.kind.tint)
                        .widgetAccentable()
                    Spacer()
                    Text(DayText.full(shown.occurrence.day, calendar: calendar))
                        .font(.caption).foregroundStyle(.secondary)
                }
                CourseRows(meal: shown.occurrence.meal, showOriginal: entry.showOriginal, lineLimit: 1)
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
                        ForEach(slice.meals) { occurrence in
                            VStack(alignment: .leading, spacing: 3) {
                                MealTitle(kind: occurrence.meal.kind, start: occurrence.start,
                                          prefix: entry.current?.id == occurrence.id ? "现在" : nil)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(occurrence.meal.kind.tint)
                                    .widgetAccentable()
                                CourseRows(meal: occurrence.meal, showOriginal: entry.showOriginal, lineLimit: 1, spacing: 2)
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
