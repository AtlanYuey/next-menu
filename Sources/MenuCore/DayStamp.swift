import Foundation

/// A calendar day without a time zone, stored as "yyyy-MM-dd".
struct DayStamp: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    var year: Int
    var month: Int
    var day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init?(_ string: String) {
        let parts = string.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1900...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              calendar.component(.day, from: date) == day else { return nil }
        self.init(year: year, month: month, day: day)
    }

    init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    var string: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    var description: String { string }

    /// "12.07"
    var shortLabel: String {
        String(format: "%02d.%02d", month, day)
    }

    static func < (lhs: DayStamp, rhs: DayStamp) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    func date(_ calendar: Calendar, hour: Int = 0, minute: Int = 0) -> Date {
        var parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        parts.calendar = calendar
        parts.timeZone = calendar.timeZone
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    func adding(days: Int, calendar: Calendar) -> DayStamp {
        let base = date(calendar, hour: 12)
        let moved = calendar.date(byAdding: .day, value: days, to: base) ?? base
        return DayStamp(moved, calendar: calendar)
    }

    /// Monday = 1 … Sunday = 7.
    func weekday(_ calendar: Calendar) -> Weekday {
        let value = calendar.component(.weekday, from: date(calendar, hour: 12))
        return Weekday(gregorian: value)
    }

    func mondayOfWeek(_ calendar: Calendar) -> DayStamp {
        adding(days: 1 - weekday(calendar).rawValue, calendar: calendar)
    }

    func days(until other: DayStamp, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: date(calendar, hour: 12), to: other.date(calendar, hour: 12)).day ?? 0
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let value = DayStamp(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid day \(raw)")
        }
        self = value
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

enum Weekday: Int, CaseIterable, Codable, Sendable, Identifiable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    var id: Int { rawValue }

    init(gregorian value: Int) {
        // Calendar: Sunday = 1 … Saturday = 7.
        self = Weekday(rawValue: value == 1 ? 7 : value - 1) ?? .monday
    }

    var chinese: String {
        ["周一", "周二", "周三", "周四", "周五", "周六", "周日"][rawValue - 1]
    }

    var key: String {
        ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"][rawValue - 1]
    }

    /// Accepts English, Spanish and Chinese names, and 1…7 (Monday first).
    init?(loose value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "es"))
        let table: [String: Weekday] = [
            "monday": .monday, "mon": .monday, "lunes": .monday, "lun": .monday, "周一": .monday, "星期一": .monday, "1": .monday,
            "tuesday": .tuesday, "tue": .tuesday, "martes": .tuesday, "mar": .tuesday, "周二": .tuesday, "星期二": .tuesday, "2": .tuesday,
            "wednesday": .wednesday, "wed": .wednesday, "miercoles": .wednesday, "mie": .wednesday, "周三": .wednesday, "星期三": .wednesday, "3": .wednesday,
            "thursday": .thursday, "thu": .thursday, "jueves": .thursday, "jue": .thursday, "周四": .thursday, "星期四": .thursday, "4": .thursday,
            "friday": .friday, "fri": .friday, "viernes": .friday, "vie": .friday, "周五": .friday, "星期五": .friday, "5": .friday,
            "saturday": .saturday, "sat": .saturday, "sabado": .saturday, "sab": .saturday, "周六": .saturday, "星期六": .saturday, "6": .saturday,
            "sunday": .sunday, "sun": .sunday, "domingo": .sunday, "dom": .sunday, "周日": .sunday, "星期日": .sunday, "星期天": .sunday, "7": .sunday,
        ]
        guard let day = table[text] else { return nil }
        self = day
    }
}

extension Calendar {
    /// Gregorian, Monday first, in the device's current time zone.
    static func menu(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "zh_CN")
        return calendar
    }
}
