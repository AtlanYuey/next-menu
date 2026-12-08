import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

/// The menu on the Lock Screen and in the Dynamic Island while a meal is on.
struct MenuActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MenuActivityAttributes.self) { context in
            MenuActivityView(context: context)
                .activityBackgroundTint(context.attributes.theme.color.opacity(0.18))
                .activitySystemActionForegroundColor(context.attributes.theme.color)
        } dynamicIsland: { context in
            let attributes = context.attributes
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(attributes.kind.chinese, systemImage: attributes.kind.symbol)
                        .font(.headline)
                        .foregroundStyle(attributes.theme.color)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(attributes.depart.clock) 出发")
                        .font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DishList(lines: context.state.lines, limit: 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: attributes.kind.symbol)
                    .foregroundStyle(attributes.theme.color)
            } compactTrailing: {
                Text(attributes.depart.clock)
                    .monospacedDigit()
                    .foregroundStyle(attributes.theme.color)
            } minimal: {
                Image(systemName: attributes.kind.symbol)
                    .foregroundStyle(attributes.theme.color)
            }
            .keylineTint(attributes.theme.color)
        }
    }
}

struct MenuActivityView: View {
    let context: ActivityViewContext<MenuActivityAttributes>

    var body: some View {
        let attributes = context.attributes
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(attributes.kind.chinese, systemImage: attributes.kind.symbol)
                    .font(.headline)
                    .foregroundStyle(attributes.theme.color)
                Spacer()
                if context.isStale {
                    Text("已结束")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(attributes.ready.clock) 准备 · \(attributes.depart.clock) 出发")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }
            DishList(lines: context.state.lines, limit: 4)
            if !context.isStale {
                Button(intent: SkipMealIntent(occurrence: attributes.occurrence)) {
                    Label("这顿不去了", systemImage: "xmark")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(attributes.theme.color)
            }
        }
        .padding(16)
    }
}

struct DishList: View {
    var lines: [String]
    var limit: Int

    var body: some View {
        if lines.isEmpty {
            Text("这天的菜单还没导入")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.prefix(limit).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.subheadline)
                        .lineLimit(1)
                }
                if lines.count > limit {
                    Text("还有 \(lines.count - limit) 样")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The Live Activity of a meal alarm: shown while it rings, and while it
/// counts down to leaving after "出发时再响".
struct MealAlarmActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<MealAlarmData>.self) { context in
            MealAlarmView(attributes: context.attributes, mode: context.state.mode)
                .activityBackgroundTint(context.attributes.tintColor.opacity(0.18))
        } dynamicIsland: { context in
            let data = context.attributes.metadata
            let tint = context.attributes.tintColor
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(data?.kind.chinese ?? "吃饭", systemImage: data?.kind.symbol ?? "fork.knife")
                        .font(.headline)
                        .foregroundStyle(tint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    AlarmClockText(mode: context.state.mode)
                        .font(.headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DishList(lines: data?.lines ?? [], limit: 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: data?.kind.symbol ?? "fork.knife")
                    .foregroundStyle(tint)
            } compactTrailing: {
                AlarmClockText(mode: context.state.mode)
                    .frame(maxWidth: 52)
                    .foregroundStyle(tint)
            } minimal: {
                Image(systemName: "alarm.fill")
                    .foregroundStyle(tint)
            }
            .keylineTint(tint)
        }
    }
}

struct MealAlarmView: View {
    var attributes: AlarmAttributes<MealAlarmData>
    var mode: AlarmPresentationState.Mode

    var body: some View {
        let data = attributes.metadata
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(data?.kind.chinese ?? "吃饭", systemImage: data?.kind.symbol ?? "fork.knife")
                    .font(.headline)
                    .foregroundStyle(attributes.tintColor)
                Spacer()
                if let depart = data?.depart {
                    Text("\(depart.clock) 出发")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }
            HStack(alignment: .firstTextBaseline) {
                AlarmClockText(mode: mode)
                    .font(.title.weight(.semibold))
                Spacer()
            }
            DishList(lines: data?.lines ?? [], limit: 4)
        }
        .padding(16)
    }
}

struct AlarmClockText: View {
    var mode: AlarmPresentationState.Mode

    var body: some View {
        switch mode {
        case .countdown(let countdown):
            let now = Date()
            Text(timerInterval: now...max(countdown.fireDate, now), countsDown: true)
                .monospacedDigit()
        case .paused:
            Image(systemName: "pause.fill")
        case .alert:
            Image(systemName: "bell.and.waves.left.and.right.fill")
        default:
            Image(systemName: "alarm")
        }
    }
}
