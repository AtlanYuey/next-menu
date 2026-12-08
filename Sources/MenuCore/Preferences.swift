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

/// One meal's times, and whether it is shown and rung for.
struct MealWindow: Codable, Hashable, Sendable {
    /// When the food is ready; the alarm rings then.
    var start: ClockTime
    /// When to set off for the canteen.
    var depart: ClockTime
    var showFrom: ClockTime
    var showUntil: ClockTime
    /// A hidden meal is left out of widgets, the Today tab and reminders.
    var shown: Bool = true
    /// Remind on the chosen weekdays, in the ways switched on below.
    var alarm: Bool = false
    var alarmDays: Set<Weekday> = Set(Weekday.allCases)
    /// Ring like an alarm clock at `start`.
    var ring: Bool = true
    /// Keep the menu on the Lock Screen from `showFrom` to `showUntil`.
    var pin: Bool = true

    init(start: ClockTime, depart: ClockTime, showFrom: ClockTime, showUntil: ClockTime,
         shown: Bool = true, alarm: Bool = false, alarmDays: Set<Weekday> = Set(Weekday.allCases),
         ring: Bool = true, pin: Bool = true) {
        self.start = start
        self.depart = depart
        self.showFrom = showFrom
        self.showUntil = showUntil
        self.shown = shown
        self.alarm = alarm
        self.alarmDays = alarmDays
        self.ring = ring
        self.pin = pin
    }

    static func defaults(_ kind: MealKind) -> MealWindow {
        switch kind {
        case .breakfast:
            MealWindow(start: ClockTime(8, 0), depart: ClockTime(8, 3), showFrom: ClockTime(7, 30), showUntil: ClockTime(9, 30), shown: false)
        case .lunch:
            MealWindow(start: ClockTime(13, 5), depart: ClockTime(13, 8), showFrom: ClockTime(12, 30), showUntil: ClockTime(14, 0), alarm: true)
        case .dinner:
            MealWindow(start: ClockTime(19, 8), depart: ClockTime(19, 10), showFrom: ClockTime(18, 30), showUntil: ClockTime(20, 10), alarm: true)
        }
    }

    /// The defaults of the first version, replaced when nobody changed them.
    static func firstDefaults(_ kind: MealKind) -> (start: ClockTime, showFrom: ClockTime, showUntil: ClockTime) {
        switch kind {
        case .breakfast: (ClockTime(8, 0), ClockTime(7, 30), ClockTime(9, 30))
        case .lunch: (ClockTime(13, 0), ClockTime(12, 30), ClockTime(14, 0))
        case .dinner: (ClockTime(19, 5), ClockTime(18, 30), ClockTime(20, 30))
        }
    }

    /// Keeps showFrom <= start <= depart < showUntil.
    func sanitized() -> MealWindow {
        var copy = self
        if copy.showFrom > copy.start { copy.showFrom = copy.start }
        if copy.depart < copy.start { copy.depart = copy.start }
        if copy.showUntil <= copy.depart { copy.showUntil = ClockTime(minutes: copy.depart.minutes + 60) }
        if copy.showUntil.minutes <= copy.showFrom.minutes { copy.showUntil = ClockTime(23, 59) }
        return copy
    }

    private enum CodingKeys: String, CodingKey {
        case start, depart, showFrom, showUntil, shown, alarm, alarmDays, ring, pin
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        start = try values.decode(ClockTime.self, forKey: .start)
        showFrom = try values.decode(ClockTime.self, forKey: .showFrom)
        showUntil = try values.decode(ClockTime.self, forKey: .showUntil)
        depart = (try? values.decode(ClockTime.self, forKey: .depart)) ?? ClockTime(minutes: start.minutes + 3)
        shown = (try? values.decode(Bool.self, forKey: .shown)) ?? true
        alarm = (try? values.decode(Bool.self, forKey: .alarm)) ?? false
        alarmDays = (try? values.decode(Set<Weekday>.self, forKey: .alarmDays)) ?? Set(Weekday.allCases)
        ring = (try? values.decode(Bool.self, forKey: .ring)) ?? true
        pin = (try? values.decode(Bool.self, forKey: .pin)) ?? true
    }
}

/// The colour the app and its widgets are drawn in.
enum ThemeColor: String, Codable, CaseIterable, Sendable, Identifiable {
    case teal, blue, indigo, purple, pink, red, orange, yellow, green, mint, brown, graphite

    var id: String { rawValue }

    var chinese: String {
        switch self {
        case .teal: "青"
        case .blue: "蓝"
        case .indigo: "靛蓝"
        case .purple: "紫"
        case .pink: "粉"
        case .red: "红"
        case .orange: "橙"
        case .yellow: "黄"
        case .green: "绿"
        case .mint: "薄荷"
        case .brown: "棕"
        case .graphite: "石墨"
        }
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
    /// Raised when stored preferences need bringing up to date.
    static let currentSchema = 2

    var windows: [MealKind: MealWindow] = Dictionary(uniqueKeysWithValues: MealKind.allCases.map { ($0, MealWindow.defaults($0)) })
    var lockScreenOutside: OutsideWindowMode = .nothing
    var homeScreenOutside: OutsideWindowMode = .nextMeal
    var showOriginal: Bool = false
    var nag: NagSettings = NagSettings()
    /// Days the canteen serves at all. Other days are left out everywhere.
    var mealDays: Set<Weekday> = MenuPreferences.workdays
    var theme: ThemeColor = .teal
    /// Tint the widget background with the theme colour.
    var tintedWidgets: Bool = true
    var updatedAt: Date = Date(timeIntervalSince1970: 0)

    func window(_ kind: MealKind) -> MealWindow {
        (windows[kind] ?? MealWindow.defaults(kind)).sanitized()
    }

    func isShown(_ kind: MealKind) -> Bool { window(kind).shown }

    var shownMeals: [MealKind] { MealKind.allCases.filter(isShown) }

    static let workdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]

    func serves(_ day: DayStamp, calendar: Calendar) -> Bool {
        mealDays.contains(day.weekday(calendar))
    }

    /// The last weekday with meals, for labels such as "12.07–12.11".
    var lastMealDay: Weekday { mealDays.max { $0.rawValue < $1.rawValue } ?? .friday }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case windows, lockScreenOutside, homeScreenOutside, showOriginal, nag, mealDays, theme, tintedWidgets, schema, updatedAt
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let schema = (try? values.decode(Int.self, forKey: .schema)) ?? 1
        let stored = (try? values.decode([String: MealWindow].self, forKey: .windows)) ?? [:]
        for kind in MealKind.allCases {
            guard var window = stored[kind.rawValue] else {
                windows[kind] = MealWindow.defaults(kind)
                continue
            }
            if schema < 2 {
                // Version 1 had no meal switches or alarms, and other times.
                let fresh = MealWindow.defaults(kind)
                let old = MealWindow.firstDefaults(kind)
                if window.start == old.start && window.showFrom == old.showFrom && window.showUntil == old.showUntil {
                    window = fresh
                } else {
                    window.shown = fresh.shown
                    window.alarm = fresh.alarm
                }
            }
            windows[kind] = window
        }
        lockScreenOutside = (try? values.decode(OutsideWindowMode.self, forKey: .lockScreenOutside)) ?? .nothing
        homeScreenOutside = (try? values.decode(OutsideWindowMode.self, forKey: .homeScreenOutside)) ?? .nextMeal
        showOriginal = (try? values.decode(Bool.self, forKey: .showOriginal)) ?? false
        nag = (try? values.decode(NagSettings.self, forKey: .nag)) ?? NagSettings()
        mealDays = (try? values.decode(Set<Weekday>.self, forKey: .mealDays)) ?? Self.workdays
        if mealDays.isEmpty { mealDays = Self.workdays }
        theme = (try? values.decode(ThemeColor.self, forKey: .theme)) ?? .teal
        tintedWidgets = (try? values.decode(Bool.self, forKey: .tintedWidgets)) ?? true
        updatedAt = (try? values.decode(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 0)
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(Dictionary(uniqueKeysWithValues: windows.map { ($0.key.rawValue, $0.value) }), forKey: .windows)
        try values.encode(lockScreenOutside, forKey: .lockScreenOutside)
        try values.encode(homeScreenOutside, forKey: .homeScreenOutside)
        try values.encode(showOriginal, forKey: .showOriginal)
        try values.encode(nag, forKey: .nag)
        try values.encode(mealDays, forKey: .mealDays)
        try values.encode(theme, forKey: .theme)
        try values.encode(tintedWidgets, forKey: .tintedWidgets)
        try values.encode(Self.currentSchema, forKey: .schema)
        try values.encode(updatedAt, forKey: .updatedAt)
    }
}
