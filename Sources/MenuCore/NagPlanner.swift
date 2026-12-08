import Foundation

/// A reminder to photograph a week's menu.
struct NagReminder: Hashable, Sendable {
    var date: Date
    var targetWeek: DayStamp

    var identifier: String {
        "nag.\(targetWeek.string).\(Int(date.timeIntervalSince1970))"
    }
}

/// Plans the "send next week's menu" reminders. Every reminder for a week
/// disappears as soon as that week's menu is saved or the week is skipped.
enum NagPlanner {
    static let identifierPrefix = "nag."

    static func plan(now: Date, weeks: [WeekMenu], settings: NagSettings, calendar: Calendar, limit: Int = 48) -> [NagReminder] {
        guard settings.enabled, limit > 0 else { return [] }
        let covered = Set(weeks.filter(\.coversWeek).map(\.weekStart))
        let thisMonday = DayStamp(now, calendar: calendar).mondayOfWeek(calendar)
        // One reminder per instant; once next week's reminders begin they replace this week's.
        var byDate: [Date: NagReminder] = [:]
        for offset in 0...2 {
            let target = thisMonday.adding(days: 7 * offset, calendar: calendar)
            guard !covered.contains(target) else { continue }
            let planned = schedule(for: target, settings: settings, calendar: calendar)
            for reminder in planned where reminder.date > now {
                byDate[reminder.date] = reminder
            }
        }
        var reminders = byDate.values.sorted { $0.date < $1.date }
        // Drop an earlier week's reminders after a later week's have started.
        var latestTarget: DayStamp?
        reminders = reminders.filter { reminder in
            if let latest = latestTarget, reminder.targetWeek < latest { return false }
            latestTarget = reminder.targetWeek
            return true
        }
        return Array(reminders.prefix(limit))
    }

    /// From the start weekday of the previous week until the end of the target week.
    static func schedule(for target: DayStamp, settings: NagSettings, calendar: Calendar) -> [NagReminder] {
        let firstDay = target.adding(days: -7 + settings.startWeekday.rawValue - 1, calendar: calendar)
        let start = settings.startTime.on(firstDay, calendar)
        let lastDay = target.adding(days: 6, calendar: calendar)
        let repeats = Set(settings.repeatTimes).sorted()
        var dates: [Date] = [start]
        var day = firstDay
        while day <= lastDay {
            for time in repeats {
                let date = time.on(day, calendar)
                if date > start { dates.append(date) }
            }
            day = day.adding(days: 1, calendar: calendar)
        }
        return Set(dates).sorted().map { NagReminder(date: $0, targetWeek: target) }
    }

    static func title(for target: DayStamp, now: Date, calendar: Calendar) -> String {
        let thisMonday = DayStamp(now, calendar: calendar).mondayOfWeek(calendar)
        if target == thisMonday { return "本周菜单还没导入" }
        if target == thisMonday.adding(days: 7, calendar: calendar) { return "该拍下周菜单了" }
        return "\(target.shortLabel) 那周的菜单还没导入"
    }
}
