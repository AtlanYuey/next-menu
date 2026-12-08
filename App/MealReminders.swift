import ActivityKit
import AlarmKit
import AppIntents
import Foundation
import SwiftUI

enum AlarmAccess: Sendable {
    case notDetermined, denied, authorized
}

/// Meal alarms (AlarmKit) and the menu on the Lock Screen (a Live Activity).
enum MealReminders {
    private static let signaturesKey = "alarmSignatures.v1"
    private static let pinnedKey = "pinnedMeals.v1"

    @concurrent
    static func access() async -> AlarmAccess {
        switch AlarmManager.shared.authorizationState {
        case .authorized: .authorized
        case .denied: .denied
        default: .notDetermined
        }
    }

    @concurrent
    static func requestAccess() async -> AlarmAccess {
        let manager = AlarmManager.shared
        if manager.authorizationState == .notDetermined {
            _ = try? await manager.requestAuthorization()
        }
        return await access()
    }

    /// Brings the system's alarms in line with the plan. An alarm that is
    /// ringing or counting down is left alone.
    @concurrent
    static func syncAlarms(_ plan: [PlannedAlarm], theme: ThemeColor) async {
        let manager = AlarmManager.shared
        guard manager.authorizationState == .authorized else { return }
        let defaults = AppGroup.defaults
        var signatures = defaults.dictionary(forKey: signaturesKey) as? [String: String] ?? [:]
        let wanted = plan.filter(\.rings)
        let wantedIDs = Set(wanted.map(\.id))
        let existing = (try? manager.alarms) ?? []

        for alarm in existing where !wantedIDs.contains(alarm.id) && alarm.state == .scheduled {
            try? manager.cancel(id: alarm.id)
            signatures[alarm.id.uuidString] = nil
        }
        for item in wanted {
            let key = item.id.uuidString
            if let current = existing.first(where: { $0.id == item.id }) {
                if current.state != .scheduled || signatures[key] == item.signature { continue }
                try? manager.cancel(id: item.id)
            }
            do {
                _ = try await manager.schedule(id: item.id, configuration: configuration(for: item, theme: theme))
                signatures[key] = item.signature
            } catch {
                signatures[key] = nil
                if let failure = error as? AlarmManager.AlarmError, failure == .maximumLimitReached { break }
            }
        }
        let live = Set(((try? manager.alarms) ?? []).map(\.id.uuidString))
        defaults.set(signatures.filter { live.contains($0.key) }, forKey: signaturesKey)
    }

    private static func configuration(for item: PlannedAlarm, theme: ThemeColor) -> AlarmManager.AlarmConfiguration<MealAlarmData> {
        let gap = item.depart.timeIntervalSince(item.fireDate)
        let canSnooze = gap >= 30
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: "\(item.kind.chinese) · \(item.depart.clock) 出发"),
            secondaryButton: canSnooze ? AlarmButton(text: "出发时再响", textColor: .white, systemImageName: "figure.walk") : nil,
            secondaryButtonBehavior: canSnooze ? .countdown : nil)
        let presentation = AlarmPresentation(
            alert: alert,
            countdown: AlarmPresentation.Countdown(title: LocalizedStringResource(stringLiteral: "\(item.depart.clock) 出发")))
        let data = MealAlarmData(kind: item.kind, occurrence: item.occurrenceID, depart: item.depart,
                                 windowEnd: item.windowEnd, groups: item.groups)
        return AlarmManager.AlarmConfiguration(
            countdownDuration: canSnooze ? Alarm.CountdownDuration(preAlert: nil, postAlert: gap) : nil,
            schedule: .fixed(item.fireDate),
            attributes: AlarmAttributes<MealAlarmData>(presentation: presentation, metadata: data, tintColor: theme.color),
            appEntityIdentifier: nil,
            stopIntent: StopMealAlarmIntent(alarmID: item.id, occurrence: item.occurrenceID),
            secondaryIntent: nil)
    }

    /// Puts the next meals' menus on the Lock Screen from the start of their
    /// window, ends the ones that are over or no longer wanted, and keeps the
    /// dishes up to date. Each meal is put up once: one the user swiped away
    /// stays away.
    @concurrent
    static func syncActivities(_ plan: [PlannedAlarm], theme: ThemeColor, now: Date) async {
        let defaults = AppGroup.defaults
        var pinned = Set(defaults.stringArray(forKey: pinnedKey) ?? [])
        let wanted = plan.filter(\.pins)

        for activity in Activity<MenuActivityAttributes>.activities {
            let attributes = activity.attributes
            let planned = wanted.first { $0.occurrenceID == attributes.occurrence }
            if let planned, attributes.windowEnd > now {
                if activity.content.state.groups != planned.groups {
                    await activity.update(ActivityContent(state: .init(groups: planned.groups), staleDate: planned.windowEnd))
                }
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            pinned.insert(attributes.occurrence)
        }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let horizon = now.addingTimeInterval(30 * 3600)
        for item in wanted.filter({ $0.showFrom < horizon }).prefix(3) where !pinned.contains(item.occurrenceID) {
            let attributes = MenuActivityAttributes(kind: item.kind, occurrence: item.occurrenceID, ready: item.fireDate,
                                                    depart: item.depart, windowEnd: item.windowEnd, theme: theme)
            let content = ActivityContent(state: MenuActivityAttributes.ContentState(groups: item.groups),
                                          staleDate: item.windowEnd, relevanceScore: 50)
            do {
                if item.showFrom <= now {
                    _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
                } else {
                    let body = item.lines.isEmpty ? "这天的菜单还没导入" : item.lines.prefix(3).joined(separator: "、")
                    let alert = AlertConfiguration(
                        title: LocalizedStringResource(stringLiteral: "\(item.kind.chinese) · \(item.fireDate.clock) 准备"),
                        body: LocalizedStringResource(stringLiteral: body),
                        sound: .default)
                    _ = try Activity.request(attributes: attributes, content: content, pushType: nil,
                                             style: .standard, alertConfiguration: alert, start: item.showFrom)
                }
                pinned.insert(item.occurrenceID)
            } catch {
                // Not allowed right now (for example from the background); tried again next time.
            }
        }
        let today = DayStamp(now, calendar: .menu())
        defaults.set(Array(MissedMeals.pruned(pinned, today: today)).sorted(), forKey: pinnedKey)
    }

    /// Lets a meal be put on the Lock Screen again, after it was skipped and restored.
    static func forgetPinned(_ occurrence: String) {
        let defaults = AppGroup.defaults
        let pinned = (defaults.stringArray(forKey: pinnedKey) ?? []).filter { $0 != occurrence }
        defaults.set(pinned, forKey: pinnedKey)
    }
}

/// The stop button of a meal alarm. Runs in the app, so it also puts the
/// next meal on the Lock Screen and keeps this one there until its window ends.
struct StopMealAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "停止吃饭闹钟"
    static let isDiscoverable = false

    @Parameter(title: "闹钟")
    var alarmID: String

    @Parameter(title: "哪一顿")
    var occurrence: String

    init() {
        alarmID = ""
        occurrence = ""
    }

    init(alarmID: UUID, occurrence: String) {
        self.alarmID = alarmID.uuidString
        self.occurrence = occurrence
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try? AlarmManager.shared.stop(id: id) }
        await MenuActivities.end(occurrence: occurrence, keepUntilWindowEnd: true)
        await AppModel.shared.refreshMealReminders()
        return .result()
    }
}

/// For Shortcuts: skip the next meal.
struct SkipNextMealIntent: AppIntent {
    static let title: LocalizedStringResource = "下一顿不去了"
    static let description = IntentDescription("不提醒下一顿：取消它的闹钟，并从锁屏上拿掉菜单。")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let next = AppModel.shared.nextRemindedMeal() else {
            return .result(dialog: "接下来没有要提醒的饭。")
        }
        await AppModel.shared.skipMeal(next.occurrenceID)
        return .result(dialog: IntentDialog(stringLiteral: "好的，\(DayText.relative(next.day, to: Date(), calendar: .menu()))\(next.kind.chinese)不提醒了。"))
    }
}

/// For Shortcuts automations ("arrive at" / "leave" a place): tells the app
/// whether you are at home, without giving it your location.
struct SetAtHomeIntent: AppIntent {
    static let title: LocalizedStringResource = "设置是否在宿舍"
    static let description = IntentDescription("不在宿舍时不响吃饭闹钟。可以放在快捷指令的“到达”“离开”自动化里。")

    @Parameter(title: "在宿舍", default: true)
    var atHome: Bool

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppModel.shared.setAway(!atHome)
        await AppModel.shared.refreshMealReminders()
        return .result(dialog: atHome ? "已设为在宿舍，按时提醒。" : "已设为不在宿舍，先不响闹钟。")
    }
}
