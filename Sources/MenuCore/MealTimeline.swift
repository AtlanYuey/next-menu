import Foundation

/// One served meal placed on the calendar.
struct MealOccurrence: Hashable, Sendable, Identifiable {
    var day: DayStamp
    var meal: Meal
    var start: Date
    var depart: Date
    var showFrom: Date
    var showUntil: Date

    var id: String { day.string + "." + meal.kind.rawValue }
}

/// What a widget shows at one moment.
struct MealMoment: Hashable, Sendable {
    var date: Date
    /// The meal whose display window contains `date`.
    var current: MealOccurrence?
    /// The next meal whose window has not started yet.
    var next: MealOccurrence?
}

struct MealTimeline: Sendable {
    let occurrences: [MealOccurrence]
    let calendar: Calendar

    init(weeks: [WeekMenu], preferences: MenuPreferences, calendar: Calendar) {
        self.calendar = calendar
        var items: [MealOccurrence] = []
        var seen = Set<String>()
        // Newer edits of the same week win.
        for week in weeks.filter({ !$0.deleted && !$0.skipped }).sorted(by: { $0.updatedAt > $1.updatedAt }) {
            for day in week.days where preferences.serves(day.date, calendar: calendar) {
                for meal in day.servedMeals where preferences.isShown(meal.kind) {
                    let key = day.date.string + meal.kind.rawValue
                    guard seen.insert(key).inserted else { continue }
                    let window = preferences.window(meal.kind)
                    items.append(MealOccurrence(
                        day: day.date, meal: meal,
                        start: window.start.on(day.date, calendar),
                        depart: window.depart.on(day.date, calendar),
                        showFrom: window.showFrom.on(day.date, calendar),
                        showUntil: window.showUntil.on(day.date, calendar)))
                }
            }
        }
        occurrences = items.sorted { $0.showFrom < $1.showFrom }
    }

    func moment(at date: Date) -> MealMoment {
        let current = occurrences.last { $0.showFrom <= date && date < $0.showUntil }
        let next = occurrences.first { $0.showFrom > date }
        return MealMoment(date: date, current: current, next: next)
    }

    /// The instants at which a widget's content changes, starting with `now`.
    func changeDates(from now: Date, horizon: TimeInterval = 7 * 86_400) -> [Date] {
        let end = now.addingTimeInterval(horizon)
        var dates: Set<Date> = [now]
        for item in occurrences {
            for instant in [item.showFrom, item.showUntil] where instant > now && instant <= end {
                dates.insert(instant)
            }
        }
        // Day changes matter for widgets that show "today".
        var day = DayStamp(now, calendar: calendar).adding(days: 1, calendar: calendar)
        while day.date(calendar) <= end {
            dates.insert(day.date(calendar))
            day = day.adding(days: 1, calendar: calendar)
        }
        return dates.sorted()
    }

    func meals(on day: DayStamp) -> [MealOccurrence] {
        occurrences.filter { $0.day == day }
    }

    /// The days from `day` on that have any served meal, limited to `count`.
    func upcomingDays(from day: DayStamp, count: Int) -> [DayStamp] {
        var result: [DayStamp] = []
        for item in occurrences where item.day >= day && !result.contains(item.day) {
            result.append(item.day)
            if result.count == count { break }
        }
        return result
    }
}
