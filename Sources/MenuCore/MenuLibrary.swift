import Foundation

/// JSON coding shared by the local file, iCloud and exported archives.
enum MenuCoding {
    static func encoder(pretty: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}

/// All weeks on this device. Deletions stay as tombstones for a while so
/// they reach the other devices instead of being resurrected by them.
struct MenuLibrary: Codable, Hashable, Sendable {
    var weeks: [WeekMenu] = []

    init(weeks: [WeekMenu] = []) {
        self.weeks = []
        for week in weeks { _ = absorb(week, policy: .newerWins) }
    }

    /// Weeks to show, newest first.
    var visible: [WeekMenu] {
        weeks.filter { !$0.deleted }.sorted { $0.weekStart > $1.weekStart }
    }

    func week(_ start: DayStamp) -> WeekMenu? {
        weeks.first { $0.weekStart == start && !$0.deleted }
    }

    func week(containing day: DayStamp, calendar: Calendar) -> WeekMenu? {
        week(day.mondayOfWeek(calendar))
    }

    /// Saves an edited or new week, stamped now so it wins everywhere.
    mutating func save(_ week: WeekMenu, now: Date = Date()) {
        var copy = week.normalized()
        copy.deleted = false
        copy.updatedAt = max(now, (self.weeks.first { $0.weekStart == week.weekStart }?.updatedAt ?? .distantPast).addingTimeInterval(0.001))
        replace(copy)
    }

    mutating func delete(_ start: DayStamp, now: Date = Date()) {
        guard var existing = weeks.first(where: { $0.weekStart == start }) else { return }
        existing.deleted = true
        existing.days = []
        existing.skipped = false
        existing.updatedAt = max(now, existing.updatedAt.addingTimeInterval(0.001))
        replace(existing)
    }

    /// Marks a week as "no menu expected", which also stops its reminders.
    mutating func skip(_ start: DayStamp, now: Date = Date()) {
        var week = weeks.first { $0.weekStart == start } ?? WeekMenu(weekStart: start, days: [])
        week.skipped = true
        week.deleted = false
        week.updatedAt = max(now, week.updatedAt.addingTimeInterval(0.001))
        replace(week)
    }

    enum MergePolicy: Sendable {
        /// Last writer wins, ties broken by ID so every device agrees.
        case newerWins
        /// The incoming week replaces the local one and is stamped `now`.
        case incomingWins(now: Date)
    }

    struct MergeResult: Equatable, Sendable {
        var added = 0
        var updated = 0
        var unchanged = 0
        var changed: Bool { added + updated > 0 }
    }

    @discardableResult
    mutating func merge(_ incoming: [WeekMenu], policy: MergePolicy = .newerWins) -> MergeResult {
        var result = MergeResult()
        for week in incoming {
            switch absorb(week, policy: policy) {
            case .added: result.added += 1
            case .updated: result.updated += 1
            case .unchanged: result.unchanged += 1
            }
        }
        return result
    }

    private enum Outcome { case added, updated, unchanged }

    private mutating func absorb(_ week: WeekMenu, policy: MergePolicy) -> Outcome {
        var incoming = week
        guard let index = weeks.firstIndex(where: { $0.weekStart == week.weekStart }) else {
            if case .incomingWins(let now) = policy { incoming.updatedAt = now }
            weeks.append(incoming)
            return .added
        }
        let local = weeks[index]
        switch policy {
        case .newerWins:
            guard Self.wins(incoming, over: local) else { return .unchanged }
        case .incomingWins(let now):
            if incoming.deleted && !local.deleted { return .unchanged }
            guard incoming.days != local.days || incoming.skipped != local.skipped || local.deleted else { return .unchanged }
            incoming.updatedAt = max(now, local.updatedAt.addingTimeInterval(0.001))
        }
        weeks[index] = incoming
        return .updated
    }

    static func wins(_ candidate: WeekMenu, over current: WeekMenu) -> Bool {
        if candidate == current { return false }
        let a = candidate.updatedAt.timeIntervalSince1970, b = current.updatedAt.timeIntervalSince1970
        if abs(a - b) > 0.000_5 { return a > b }
        return candidate.id.uuidString > current.id.uuidString
    }

    private mutating func replace(_ week: WeekMenu) {
        if let index = weeks.firstIndex(where: { $0.weekStart == week.weekStart }) {
            weeks[index] = week
        } else {
            weeks.append(week)
        }
    }

    /// Drops old weeks and tombstones that every device has had time to see.
    mutating func prune(now: Date, calendar: Calendar, keepWeeks: Int = 52, tombstoneDays: Int = 45) {
        let thisMonday = DayStamp(now, calendar: calendar).mondayOfWeek(calendar)
        let oldest = thisMonday.adding(days: -7 * keepWeeks, calendar: calendar)
        let tombstoneLimit = now.addingTimeInterval(-Double(tombstoneDays) * 86_400)
        weeks.removeAll { week in
            week.weekStart < oldest || (week.deleted && week.updatedAt < tombstoneLimit)
        }
    }
}

/// The file exchanged by export, AirDrop and "open in".
struct MenuArchive: Codable, Sendable {
    static let format = "next-menu"
    static let currentVersion = 1
    static let fileExtension = "nextmenu"

    var format: String = MenuArchive.format
    var version: Int = MenuArchive.currentVersion
    var exportedAt: Date
    var weeks: [WeekMenu]
    /// Present only in a full backup.
    var preferences: MenuPreferences?
    /// Service settings without keys. Present only in a full backup.
    var services: ServiceCatalog?

    init(weeks: [WeekMenu], preferences: MenuPreferences? = nil, services: ServiceCatalog? = nil, exportedAt: Date = Date()) {
        self.weeks = weeks.filter { !$0.deleted }.map { $0.normalized() }
        self.preferences = preferences
        self.services = services
        self.exportedAt = exportedAt
    }

    var isFullBackup: Bool { preferences != nil || services != nil }

    func encoded() throws -> Data {
        try MenuCoding.encoder(pretty: true).encode(self)
    }

    enum ArchiveError: LocalizedError, Equatable {
        case notAnArchive, newerVersion, tooLarge
        var errorDescription: String? {
            switch self {
            case .notAnArchive: "这不是菜单导出文件。"
            case .newerVersion: "这个文件来自更新版本的 App，请先更新。"
            case .tooLarge: "文件太大，无法导入。"
            }
        }
    }

    static func decode(_ data: Data) throws -> MenuArchive {
        guard data.count <= 20_000_000 else { throw ArchiveError.tooLarge }
        struct Header: Decodable { let format: String?; let version: Int? }
        guard let header = try? MenuCoding.decoder().decode(Header.self, from: data), header.format == format else {
            // A bare week or list of weeks is accepted too.
            if let week = try? MenuCoding.decoder().decode(WeekMenu.self, from: data) {
                return MenuArchive(weeks: [week])
            }
            if let weeks = try? MenuCoding.decoder().decode([WeekMenu].self, from: data), !weeks.isEmpty {
                return MenuArchive(weeks: weeks)
            }
            throw ArchiveError.notAnArchive
        }
        guard (header.version ?? 1) <= currentVersion else { throw ArchiveError.newerVersion }
        do {
            var archive = try MenuCoding.decoder().decode(MenuArchive.self, from: data)
            archive.weeks = archive.weeks.filter { !$0.deleted }.map { week in
                var week = week.normalized()
                week.weekStart = week.weekStart.mondayOfWeek(.menu())
                return week
            }
            return archive
        } catch {
            throw ArchiveError.notAnArchive
        }
    }

    func suggestedFileName(calendar: Calendar) -> String {
        if isFullBackup { return "菜单备份 \(DayStamp(exportedAt, calendar: calendar).string).\(Self.fileExtension)" }
        if weeks.count == 1, let week = weeks.first { return "菜单 \(week.weekStart.string).\(Self.fileExtension)" }
        return "菜单 \(weeks.count) 周.\(Self.fileExtension)"
    }
}

/// Keys and values in the iCloud key-value store. One key per week keeps
/// every write small and lets devices merge week by week.
enum CloudKeys {
    static let weekPrefix = "w."
    static let preferences = "prefs"
    static let services = "services"
    /// iCloud key-value storage allows 1 MB in all; keep well under it.
    static let budgetBytes = 900_000

    static func key(for week: DayStamp) -> String { weekPrefix + week.string }

    static func week(fromKey key: String) -> DayStamp? {
        guard key.hasPrefix(weekPrefix) else { return nil }
        return DayStamp(String(key.dropFirst(weekPrefix.count)))
    }

    static func encode<Value: Encodable>(_ value: Value) -> Data? {
        try? MenuCoding.encoder().encode(value)
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from object: Any?) -> Value? {
        guard let data = object as? Data else { return nil }
        return try? MenuCoding.decoder().decode(type, from: data)
    }

    /// The weeks worth syncing, newest first, within the storage budget.
    static func weeksToSync(_ library: MenuLibrary, now: Date, calendar: Calendar, keepWeeks: Int = 12) -> [(key: String, data: Data)] {
        let oldest = DayStamp(now, calendar: calendar).mondayOfWeek(calendar).adding(days: -7 * keepWeeks, calendar: calendar)
        var used = 0
        var result: [(String, Data)] = []
        for week in library.weeks.sorted(by: { $0.weekStart > $1.weekStart }) where week.weekStart >= oldest {
            guard let data = encode(week) else { continue }
            guard used + data.count < budgetBytes else { break }
            used += data.count
            result.append((key(for: week.weekStart), data))
        }
        return result
    }
}

/// Plain text for copying or sharing one week.
enum MenuText {
    static func week(_ week: WeekMenu, calendar: Calendar, showOriginal: Bool) -> String {
        var lines = ["菜单 \(week.rangeLabel(calendar))"]
        for day in week.days where !day.servedMeals.isEmpty {
            lines.append("")
            lines.append("\(day.date.shortLabel) \(day.date.weekday(calendar).chinese)")
            for meal in day.servedMeals {
                lines.append("【\(meal.kind.chinese)】" + (meal.note.isEmpty ? "" : " \(meal.note)"))
                for course in meal.orderedCourses {
                    let dishes = course.dishes.map { dish in
                        showOriginal && !dish.original.isEmpty && dish.original != dish.display ? "\(dish.display)（\(dish.original)）" : dish.display
                    }
                    lines.append("  \(course.title)：\(dishes.joined(separator: " / "))")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
