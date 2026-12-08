import ActivityKit
import AlarmKit
import AppIntents
import Foundation
import SwiftUI

extension Notification.Name {
    /// A meal reminder was skipped or an alarm stopped; plans need redoing.
    static let mealPlanChanged = Notification.Name("MealPlanChanged")
}

/// What a meal alarm carries to its Live Activity.
struct MealAlarmData: AlarmMetadata {
    var kind: MealKind
    var occurrence: String
    var depart: Date
    var windowEnd: Date
    /// One group per course, one entry per alternative.
    var groups: [[String]]
}

/// The menu kept on the Lock Screen while a meal is on.
struct MenuActivityAttributes: ActivityAttributes, Sendable {
    struct ContentState: Codable, Hashable, Sendable {
        /// One group per course, one entry per alternative.
        var groups: [[String]]
    }

    var kind: MealKind
    var occurrence: String
    var ready: Date
    var depart: Date
    var windowEnd: Date
    var theme: ThemeColor
}

/// Reminder state on this device, shared with the widgets' buttons.
enum ReminderState {
    private static let missedKey = "missedMeals.v1"
    private static let awayKey = "awayFromHome.v1"

    static var missed: Set<String> {
        get { Set(AppGroup.defaults.stringArray(forKey: missedKey) ?? []) }
        set { AppGroup.defaults.set(Array(newValue).sorted(), forKey: missedKey) }
    }

    static func miss(_ occurrence: String) { missed.insert(occurrence) }
    static func unmiss(_ occurrence: String) { missed.remove(occurrence) }

    /// Set by the home geofence or by the Shortcuts actions.
    static var away: Bool {
        get { AppGroup.defaults.bool(forKey: awayKey) }
        set { AppGroup.defaults.set(newValue, forKey: awayKey) }
    }
}

enum MenuActivities {
    /// Ends the Lock Screen menu of one meal, at once or when its time is up.
    @concurrent
    static func end(occurrence: String, keepUntilWindowEnd: Bool) async {
        for activity in Activity<MenuActivityAttributes>.activities where activity.attributes.occurrence == occurrence {
            let end = activity.attributes.windowEnd
            if keepUntilWindowEnd && end > Date() {
                await activity.end(activity.content, dismissalPolicy: .after(end))
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

enum MealSkipping {
    /// No alarm and no Lock Screen menu for this meal.
    static func skip(_ occurrence: String) async {
        ReminderState.miss(occurrence)
        if let parts = PlannedAlarm.occurrence(occurrence) {
            try? AlarmManager.shared.cancel(id: PlannedAlarm.identity(parts.day, parts.kind))
        }
        await MenuActivities.end(occurrence: occurrence, keepUntilWindowEnd: false)
        NotificationCenter.default.post(name: .mealPlanChanged, object: nil)
    }
}

/// "这顿不去了" on the Lock Screen menu.
struct SkipMealIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "这顿不去了"
    static let description = IntentDescription("取消这一顿的闹钟，并从锁屏上拿掉菜单。")
    static let isDiscoverable = false

    @Parameter(title: "哪一顿")
    var occurrence: String

    init() {
        occurrence = ""
    }

    init(occurrence: String) {
        self.occurrence = occurrence
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if !occurrence.isEmpty { await MealSkipping.skip(occurrence) }
        return .result()
    }
}
