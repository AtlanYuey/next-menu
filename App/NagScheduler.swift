import Foundation
import UserNotifications

/// Local notifications asking for next week's menu.
enum NagScheduler {
    static let category = "NAG"
    static let scanAction = "SCAN"
    static let skipAction = "SKIP"
    static let weekKey = "week"

    static func registerCategories() {
        let scan = UNNotificationAction(identifier: scanAction, title: "现在拍", options: [.foreground],
                                        icon: UNNotificationActionIcon(systemImageName: "camera.viewfinder"))
        let skip = UNNotificationAction(identifier: skipAction, title: "这周不用", options: [],
                                        icon: UNNotificationActionIcon(systemImageName: "calendar.badge.minus"))
        let category = UNNotificationCategory(identifier: category, actions: [scan, skip], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    @concurrent
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @concurrent
    static func isAuthorized() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    /// Replaces every pending reminder with a fresh plan. Delivered reminders
    /// for weeks that have arrived are cleared too.
    @concurrent
    static func reschedule(weeks: [WeekMenu], settings: NagSettings, enabledOnDevice: Bool) async {
        let center = UNUserNotificationCenter.current()
        let calendar = Calendar.menu()
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(NagPlanner.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let covered = Set(weeks.filter(\.coversWeek).map(\.weekStart.string))
        let delivered = await center.deliveredNotifications()
            .map(\.request)
            .filter { request in
                request.identifier.hasPrefix(NagPlanner.identifierPrefix)
                    && (!enabledOnDevice || covered.contains(request.content.userInfo[weekKey] as? String ?? ""))
            }
            .map(\.identifier)
        center.removeDeliveredNotifications(withIdentifiers: delivered)

        guard enabledOnDevice, settings.enabled, await isAuthorized() else { return }
        for reminder in NagPlanner.plan(now: Date(), weeks: weeks, settings: settings, calendar: calendar) {
            let content = UNMutableNotificationContent()
            content.title = NagPlanner.title(for: reminder.targetWeek, now: reminder.date, calendar: calendar)
            content.body = "拍一张菜单照片，识别和翻译会自动完成。"
            content.sound = .default
            content.categoryIdentifier = category
            content.threadIdentifier = "nag"
            content.interruptionLevel = .active
            content.userInfo = [weekKey: reminder.targetWeek.string]
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
        }
    }

    @concurrent
    static func sendTest() async {
        let content = UNMutableNotificationContent()
        content.title = "该拍下周菜单了"
        content.body = "这是一条测试提醒。"
        content.sound = .default
        content.categoryIdentifier = category
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test.\(UUID().uuidString)", content: content, trigger: trigger))
    }
}
