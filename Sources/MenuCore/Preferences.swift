import Foundation

struct ClockTime: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    var hour: Int
    var minute: Int

    init(_ hour: Int, _ minute: Int = 0) {
        self.hour = max(0, min(23, hour))
        self.minute = max(0, min(59, minute))
    }

    init(minutes: Int) {
        let value = ((minutes % 1440) + 1440) % 1440
        self.init(value / 60, value % 60)
    }

    var minutes: Int { hour * 60 + minute }

    var description: String { String(format: "%02d:%02d", hour, minute) }

    static func < (lhs: ClockTime, rhs: ClockTime) -> Bool { lhs.minutes < rhs.minutes }

    func on(_ day: DayStamp, _ calendar: Calendar) -> Date {
        day.date(calendar, hour: hour, minute: minute)
    }

    init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        self.init(parts.hour ?? 0, parts.minute ?? 0)
    }
}

/// When a meal starts, and when it is shown as "current" on widgets.
struct MealWindow: Codable, Hashable, Sendable {
    var start: ClockTime
    var showFrom: ClockTime
    var showUntil: ClockTime

    static func defaults(_ kind: MealKind) -> MealWindow {
        switch kind {
        case .breakfast: MealWindow(start: ClockTime(8, 0), showFrom: ClockTime(7, 30), showUntil: ClockTime(9, 30))
        case .lunch: MealWindow(start: ClockTime(13, 0), showFrom: ClockTime(12, 30), showUntil: ClockTime(14, 0))
        case .dinner: MealWindow(start: ClockTime(19, 5), showFrom: ClockTime(18, 30), showUntil: ClockTime(20, 30))
        }
    }

    /// Keeps showFrom <= start < showUntil.
    func sanitized() -> MealWindow {
        var copy = self
        if copy.showFrom > copy.start { copy.showFrom = copy.start }
        if copy.showUntil <= copy.start { copy.showUntil = ClockTime(minutes: copy.start.minutes + 60) }
        if copy.showUntil.minutes <= copy.showFrom.minutes { copy.showUntil = ClockTime(23, 59) }
        return copy
    }
}

/// What widgets show between meal windows.
enum OutsideWindowMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case nextMeal, nothing
    var id: String { rawValue }
    var chinese: String { self == .nextMeal ? "预告下一顿" : "不显示" }
}

struct NagSettings: Codable, Hashable, Sendable {
    var enabled: Bool = true
    /// The weekday before the target week on which reminders begin.
    var startWeekday: Weekday = .friday
    var startTime: ClockTime = ClockTime(18, 0)
    /// Reminders repeated every day after the first one until the menu arrives.
    var repeatTimes: [ClockTime] = [ClockTime(12, 0), ClockTime(17, 0)]
}

/// Preferences that follow the user to every device.
struct MenuPreferences: Codable, Hashable, Sendable {
    var windows: [MealKind: MealWindow] = Dictionary(uniqueKeysWithValues: MealKind.allCases.map { ($0, MealWindow.defaults($0)) })
    var lockScreenOutside: OutsideWindowMode = .nothing
    var homeScreenOutside: OutsideWindowMode = .nextMeal
    var showOriginal: Bool = false
    var nag: NagSettings = NagSettings()
    var updatedAt: Date = Date(timeIntervalSince1970: 0)

    func window(_ kind: MealKind) -> MealWindow {
        (windows[kind] ?? MealWindow.defaults(kind)).sanitized()
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case windows, lockScreenOutside, homeScreenOutside, showOriginal, nag, updatedAt
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try values.decodeIfPresent([String: MealWindow].self, forKey: .windows) ?? [:]
        for kind in MealKind.allCases {
            windows[kind] = stored[kind.rawValue] ?? MealWindow.defaults(kind)
        }
        lockScreenOutside = (try? values.decode(OutsideWindowMode.self, forKey: .lockScreenOutside)) ?? .nothing
        homeScreenOutside = (try? values.decode(OutsideWindowMode.self, forKey: .homeScreenOutside)) ?? .nextMeal
        showOriginal = (try? values.decode(Bool.self, forKey: .showOriginal)) ?? false
        nag = (try? values.decode(NagSettings.self, forKey: .nag)) ?? NagSettings()
        updatedAt = (try? values.decode(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 0)
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(Dictionary(uniqueKeysWithValues: windows.map { ($0.key.rawValue, $0.value) }), forKey: .windows)
        try values.encode(lockScreenOutside, forKey: .lockScreenOutside)
        try values.encode(homeScreenOutside, forKey: .homeScreenOutside)
        try values.encode(showOriginal, forKey: .showOriginal)
        try values.encode(nag, forKey: .nag)
        try values.encode(updatedAt, forKey: .updatedAt)
    }
}
