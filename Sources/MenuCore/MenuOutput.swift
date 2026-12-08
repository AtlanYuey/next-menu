import Foundation

/// The menu as a model returns it. Decoding is lenient: models rename keys,
/// use numbers for strings, or add fields. Validation happens afterwards.
struct MenuOutput: Decodable, Sendable {
    struct DishItem: Decodable, Sendable {
        var es: String
        var zh: String

        private enum Keys: String, CodingKey {
            case es, zh, original, spanish, name, chinese, translation, cn
        }

        init(es: String, zh: String) {
            self.es = es
            self.zh = zh
        }

        init(from decoder: any Decoder) throws {
            if let single = try? decoder.singleValueContainer(), let text = try? single.decode(String.self) {
                es = text
                zh = ""
                return
            }
            let values = try decoder.container(keyedBy: Keys.self)
            es = values.firstString(.es, .original, .spanish, .name) ?? ""
            zh = values.firstString(.zh, .chinese, .translation, .cn) ?? ""
        }
    }

    struct CourseItem: Decodable, Sendable {
        var course: CourseKind
        var label: String
        var dishes: [DishItem]

        private enum Keys: String, CodingKey {
            case course, kind, type, label, heading, dishes, options, items
        }

        init(course: CourseKind, label: String, dishes: [DishItem]) {
            self.course = course
            self.label = label
            self.dishes = dishes
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Keys.self)
            let kind = values.firstString(.course, .kind, .type) ?? ""
            label = values.firstString(.label, .heading) ?? ""
            course = CourseKind(loose: kind) ?? CourseKind(loose: label) ?? .other
            dishes = values.lenientArray(DishItem.self, .dishes, .options, .items)
        }
    }

    struct MealItem: Decodable, Sendable {
        var meal: MealKind?
        var served: Bool
        var note: String
        var courses: [CourseItem]

        private enum Keys: String, CodingKey {
            case meal, kind, type, served, available, note, courses
        }

        init(meal: MealKind?, served: Bool, note: String, courses: [CourseItem]) {
            self.meal = meal
            self.served = served
            self.note = note
            self.courses = courses
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Keys.self)
            meal = (values.firstString(.meal, .kind, .type)).flatMap(MealKind.init(loose:))
            served = values.firstBool(.served, .available) ?? true
            note = values.firstString(.note) ?? ""
            courses = values.lenientArray(CourseItem.self, .courses)
        }
    }

    struct DayItem: Decodable, Sendable {
        var weekday: Weekday?
        var date: DayStamp?
        var meals: [MealItem]

        private enum Keys: String, CodingKey {
            case weekday, day, date, meals
        }

        init(weekday: Weekday?, date: DayStamp?, meals: [MealItem]) {
            self.weekday = weekday
            self.date = date
            self.meals = meals
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Keys.self)
            weekday = values.firstString(.weekday, .day).flatMap(Weekday.init(loose:))
            date = values.firstString(.date).flatMap(DayStamp.init)
            meals = values.lenientArray(MealItem.self, .meals)
        }
    }

    var foundMenu: Bool
    var weekStart: DayStamp?
    var days: [DayItem]
    var warnings: [String]

    private enum Keys: String, CodingKey {
        case found_menu, foundMenu, week_start, weekStart, days, warnings
    }

    init(foundMenu: Bool, weekStart: DayStamp?, days: [DayItem], warnings: [String]) {
        self.foundMenu = foundMenu
        self.weekStart = weekStart
        self.days = days
        self.warnings = warnings
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        guard values.contains(.days) else { throw AIError.invalidResponse }
        foundMenu = values.firstBool(.found_menu, .foundMenu) ?? true
        weekStart = values.firstString(.week_start, .weekStart).flatMap(DayStamp.init)
        days = values.lenientArray(DayItem.self, .days)
        warnings = (try? values.decode([String].self, forKey: .warnings)) ?? []
    }

    /// Turns the model's answer into a week, choosing which week it belongs to.
    func weekMenu(context: RecognitionContext, calendar: Calendar, source: String) throws -> WeekMenu {
        guard foundMenu, !days.isEmpty else { throw AIError.noMenuFound }
        let weekStart = Self.resolveWeek(days: days, weekStart: weekStart, context: context, calendar: calendar)
        var built: [DayStamp: DayMenu] = [:]
        for (index, item) in days.enumerated() {
            let date: DayStamp
            if let explicit = item.date, explicit.mondayOfWeek(calendar) == weekStart {
                date = explicit
            } else if let weekday = item.weekday {
                date = weekStart.adding(days: weekday.rawValue - 1, calendar: calendar)
            } else if index < 7 {
                date = weekStart.adding(days: index, calendar: calendar)
            } else {
                continue
            }
            var day = built[date] ?? DayMenu(date: date, meals: [])
            for mealItem in item.meals {
                guard let kind = mealItem.meal else { continue }
                let courses = mealItem.courses.map { course in
                    Course(kind: course.course, label: course.label.trimmingCharacters(in: .whitespacesAndNewlines),
                           dishes: course.dishes.flatMap(Self.split).map { Dish(original: $0.es, chinese: $0.zh) })
                }
                if let existing = day.meals.firstIndex(where: { $0.kind == kind }) {
                    day.meals[existing].courses += courses
                    day.meals[existing].served = day.meals[existing].served || mealItem.served
                } else {
                    day.meals.append(Meal(kind: kind, served: mealItem.served, note: mealItem.note, courses: courses))
                }
            }
            built[date] = day
        }
        let week = WeekMenu(weekStart: weekStart, days: built.values.sorted { $0.date < $1.date }, source: source).normalized()
        guard week.days.contains(where: { !$0.meals.isEmpty }) else { throw AIError.noMenuFound }
        return week
    }

    /// Prefers printed dates, then the stated week, then the context's guess.
    static func resolveWeek(days: [DayItem], weekStart: DayStamp?, context: RecognitionContext, calendar: Calendar) -> DayStamp {
        let mondays = days.compactMap(\.date).map { $0.mondayOfWeek(calendar) }
        if !mondays.isEmpty {
            let counts = Dictionary(grouping: mondays, by: { $0 }).mapValues(\.count)
            if let best = counts.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) })?.key,
               abs(best.days(until: context.today, calendar: calendar)) <= 60 {
                return best
            }
        }
        if let weekStart {
            let monday = weekStart.mondayOfWeek(calendar)
            if abs(monday.days(until: context.today, calendar: calendar)) <= 60 { return monday }
        }
        return context.suggestedWeek
    }

    /// "Yogur o fruta" in one entry becomes two choices when both sides translate apart.
    static func split(_ dish: DishItem) -> [DishItem] {
        let separators = [" O ", " o ", " / "]
        for separator in separators where dish.es.contains(separator) {
            let spanish = dish.es.components(separatedBy: separator).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let chinese = dish.zh.components(separatedBy: CharacterSet(charactersIn: "/／或")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if spanish.count > 1, spanish.count == chinese.count {
                return zip(spanish, chinese).map { DishItem(es: $0, zh: $1) }
            }
        }
        return [dish]
    }
}

extension MenuOutput {
    /// Accepts a bare object, a fenced block, a short preamble, and answers
    /// whose final brackets were cut off.
    static func decode(from message: String) throws -> MenuOutput {
        try JSONPayload.decode(MenuOutput.self, from: message)
    }
}

enum JSONPayload {
    static func decode<Output: Decodable>(_ type: Output.Type, from message: String) throws -> Output {
        var json = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if json.hasPrefix("```"), let newline = json.firstIndex(of: "\n") {
            json = String(json[json.index(after: newline)...])
            if let fence = json.range(of: "```", options: .backwards) { json = String(json[..<fence.lowerBound]) }
            json = json.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let decoder = JSONDecoder()
        if let decoded = try? decoder.decode(Output.self, from: Data(json.utf8)) { return decoded }
        guard let open = json.firstIndex(of: "{") else { throw AIError.invalidResponse }
        if let close = json.lastIndex(of: "}"), open < close,
           let decoded = try? decoder.decode(Output.self, from: Data(json[open...close].utf8)) {
            return decoded
        }
        for candidate in repairs(String(json[open...])) {
            if let decoded = try? decoder.decode(Output.self, from: Data(candidate.utf8)) { return decoded }
        }
        throw AIError.invalidResponse
    }

    /// Closes what a truncated answer left open, or cuts it back to its last complete element.
    static func repairs(_ json: String) -> [String] {
        var stack: [Character] = []
        var inString = false, escaped = false, mismatched = false
        var checkpoint: (end: String.Index, stack: [Character])?
        scan: for index in json.indices {
            let character = json[index]
            if inString {
                if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false }
                continue
            }
            switch character {
            case "\"": inString = true
            case "{": stack.append("}")
            case "[": stack.append("]")
            case "}", "]":
                guard stack.last == character else { mismatched = true; break scan }
                stack.removeLast()
                if !stack.isEmpty { checkpoint = (json.index(after: index), stack) }
            default: break
            }
        }
        var result: [String] = []
        if !stack.isEmpty, !inString, !mismatched {
            var body = json
            while let last = body.last, last.isWhitespace || last == "," { body.removeLast() }
            if let last = body.last, last != ":" { result.append(body + String(stack.reversed())) }
        }
        if let checkpoint {
            let cut = String(json[..<checkpoint.end]) + String(checkpoint.stack.reversed())
            if cut != json { result.append(cut) }
        }
        return result
    }
}

private extension KeyedDecodingContainer {
    func firstString(_ keys: Key...) -> String? {
        for key in keys {
            if let value = try? decodeIfPresent(String.self, forKey: key) { return value }
            if let value = try? decodeIfPresent(Int.self, forKey: key) { return String(value) }
        }
        return nil
    }

    func firstBool(_ keys: Key...) -> Bool? {
        for key in keys {
            if let value = try? decodeIfPresent(Bool.self, forKey: key) { return value }
            if let value = try? decodeIfPresent(String.self, forKey: key) {
                switch value.lowercased() {
                case "true", "yes", "1": return true
                case "false", "no", "0": return false
                default: continue
                }
            }
        }
        return nil
    }

    /// Skips elements that fail to decode instead of failing the whole array.
    func lenientArray<Element: Decodable>(_ type: Element.Type, _ keys: Key...) -> [Element] {
        for key in keys {
            if let boxes = try? decodeIfPresent([LenientBox<Element>].self, forKey: key) {
                return boxes.compactMap(\.value)
            }
        }
        return []
    }
}

struct LenientBox<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}
