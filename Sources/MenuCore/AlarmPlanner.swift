import Foundation

/// A meal to remind about: an alarm when it is ready, and the menu kept on
/// the Lock Screen while the meal is on.
struct PlannedAlarm: Hashable, Sendable, Identifiable {
    var id: UUID
    var day: DayStamp
    var kind: MealKind
    /// When it rings: the time the meal is ready.
    var fireDate: Date
    /// When the menu goes up on the Lock Screen.
    var showFrom: Date
    var depart: Date
    var windowEnd: Date
    /// The dishes when that day's menu is known: one group per course, one
    /// entry per alternative.
    var groups: [[String]]
    /// Ring at `fireDate`. False once that time has passed or ringing is off.
    var rings: Bool
    /// Keep the menu on the Lock Screen from `showFrom` to `windowEnd`.
    var pins: Bool

    var occurrenceID: String { Self.occurrenceID(day, kind) }

    var lines: [String] { groups.flatMap { $0 } }

    /// Changes whenever the alarm has to be set again.
    var signature: String {
        ([String(Int(fireDate.timeIntervalSince1970)), String(Int(depart.timeIntervalSince1970))]
            + groups.map { $0.joined(separator: "\u{1E}") })
            .joined(separator: "\u{1F}")
    }

    static func occurrenceID(_ day: DayStamp, _ kind: MealKind) -> String { day.string + "." + kind.rawValue }

    /// Reads back what `occurrenceID` wrote.
    static func occurrence(_ id: String) -> (day: DayStamp, kind: MealKind)? {
        let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2, let day = DayStamp(parts[0]), let kind = MealKind(rawValue: parts[1]) else { return nil }
        return (day, kind)
    }

    /// The same meal on the same day always gets the same alarm identity, so
    /// replanning keeps an alarm that is already set.
    static func identity(_ day: DayStamp, _ kind: MealKind) -> UUID {
        UUID(stable: "meal-alarm." + occurrenceID(day, kind))
    }
}

/// Plans meal reminders for the days ahead. A meal is reminded about when
/// reminders are on for that weekday, and the menu either serves it or is
/// not known yet. A skipped week, a meal the user said they will miss, or
/// being away from home (when that is checked) means no reminder.
enum AlarmPlanner {
    static func plan(now: Date, weeks: [WeekMenu], preferences: MenuPreferences, calendar: Calendar,
                     days: Int = 8, missed: Set<String> = [], away: Bool = false) -> [PlannedAlarm] {
        guard !away else { return [] }
        let live = weeks.filter { !$0.deleted }.sorted { $0.updatedAt > $1.updatedAt }
        let today = DayStamp(now, calendar: calendar)
        var result: [PlannedAlarm] = []
        for offset in 0..<max(0, days) {
            let day = today.adding(days: offset, calendar: calendar)
            guard preferences.serves(day, calendar: calendar) else { continue }
            let week = live.first { $0.weekStart == day.mondayOfWeek(calendar) }
            if week?.skipped == true { continue }
            let menuDay = week?.day(day)
            for kind in MealKind.allCases {
                let window = preferences.window(kind)
                guard window.shown, window.alarm, window.ring || window.pin,
                      window.alarmDays.contains(day.weekday(calendar)) else { continue }
                guard !missed.contains(PlannedAlarm.occurrenceID(day, kind)) else { continue }
                var groups: [[String]] = []
                if let menuDay {
                    guard let meal = menuDay.meal(kind), meal.served else { continue }
                    groups = meal.compactGroups
                }
                let fire = window.start.on(day, calendar)
                let end = window.showUntil.on(day, calendar)
                let rings = window.ring && fire > now
                let pins = window.pin && end > now
                guard rings || pins else { continue }
                result.append(PlannedAlarm(
                    id: PlannedAlarm.identity(day, kind), day: day, kind: kind, fireDate: fire,
                    showFrom: min(window.showFrom.on(day, calendar), fire),
                    depart: window.depart.on(day, calendar), windowEnd: end,
                    groups: groups, rings: rings, pins: pins))
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }
}

/// Meals the user said they will miss, kept for a little while.
enum MissedMeals {
    static func pruned(_ ids: Set<String>, today: DayStamp) -> Set<String> {
        ids.filter { id in PlannedAlarm.occurrence(id).map { $0.day >= today } ?? false }
    }
}

extension UUID {
    /// A UUID that is always the same for the same text.
    init(stable text: String) {
        func fnv(_ seed: UInt64) -> UInt64 {
            var hash = seed
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01B3
            }
            return hash
        }
        let high = fnv(0xCBF2_9CE4_8422_2325)
        let low = fnv(0x9E37_79B9_7F4A_7C15)
        var bytes = [UInt8](repeating: 0, count: 16)
        for index in 0..<8 {
            bytes[index] = UInt8(truncatingIfNeeded: high >> (8 * UInt64(index)))
            bytes[8 + index] = UInt8(truncatingIfNeeded: low >> (8 * UInt64(index)))
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        self = UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
