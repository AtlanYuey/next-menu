import Foundation
import Testing
@testable import MenuCore

let madrid = Calendar.menu(timeZone: TimeZone(identifier: "Europe/Madrid")!)

func day(_ text: String) -> DayStamp { DayStamp(text)! }

func at(_ text: String, _ hour: Int, _ minute: Int = 0) -> Date {
    day(text).date(madrid, hour: hour, minute: minute)
}

func dish(_ es: String, _ zh: String) -> Dish { Dish(original: es, chinese: zh) }

func sampleWeek(_ monday: String = "2026-12-07", updatedAt: Date = Date(timeIntervalSince1970: 1_000)) -> WeekMenu {
    let start = day(monday)
    var days: [DayMenu] = []
    for offset in 0..<5 {
        let date = start.adding(days: offset, calendar: madrid)
        days.append(DayMenu(date: date, meals: [
            Meal(kind: .lunch, courses: [
                Course(kind: .starter, dishes: [dish("Lentejas estofadas", "炖小扁豆")]),
                Course(kind: .main, dishes: [dish("Bacalao a la vizcaína", "比斯开式鳕鱼"), dish("Lasaña de carne", "肉酱千层面")]),
                Course(kind: .dessert, dishes: [dish("Yogur", "酸奶"), dish("Fruta", "水果")]),
            ]),
            Meal(kind: .dinner, served: offset != 4, courses: [
                Course(kind: .starter, dishes: [dish("Crema de calabacín", "西葫芦浓汤")]),
                Course(kind: .main, dishes: [dish("Arroz a la cubana", "古巴式米饭（番茄酱、煎蛋）")]),
            ]),
        ]))
    }
    return WeekMenu(weekStart: start, days: days, updatedAt: updatedAt)
}

@Suite struct DayStampTests {
    @Test func parsesAndRejects() {
        #expect(DayStamp("2026-12-08")?.string == "2026-12-08")
        #expect(DayStamp("2026-02-30") == nil)
        #expect(DayStamp("2026-13-01") == nil)
        #expect(DayStamp("12/08/2026") == nil)
    }

    @Test func weekMath() {
        #expect(day("2026-12-13").mondayOfWeek(madrid) == day("2026-12-07"))
        #expect(day("2026-12-07").mondayOfWeek(madrid) == day("2026-12-07"))
        #expect(day("2026-12-29").adding(days: 7, calendar: madrid) == day("2027-01-05"))
        #expect(day("2026-12-11").weekday(madrid) == .friday)
        #expect(day("2026-12-07").days(until: day("2026-12-14"), calendar: madrid) == 7)
    }

    @Test func codableAsString() throws {
        let data = try JSONEncoder().encode([day("2026-12-08")])
        #expect(String(decoding: data, as: UTF8.self) == "[\"2026-12-08\"]")
        #expect(try JSONDecoder().decode([DayStamp].self, from: data) == [day("2026-12-08")])
    }

    @Test func looseWeekdays() {
        #expect(Weekday(loose: "Miércoles") == .wednesday)
        #expect(Weekday(loose: "friday") == .friday)
        #expect(Weekday(loose: "周日") == .sunday)
        #expect(Weekday(loose: "3") == .wednesday)
        #expect(MealKind(loose: "COMIDA") == .lunch)
        #expect(CourseKind(loose: "Segundo plato") == .main)
    }
}

@Suite struct TimelineTests {
    let timeline = MealTimeline(weeks: [sampleWeek()], preferences: MenuPreferences(), calendar: madrid)

    @Test func weekendMealsAreLeftOut() {
        var week = sampleWeek()
        week.days.append(DayMenu(date: day("2026-12-12"), meals: [
            Meal(kind: .lunch, courses: [Course(kind: .main, dishes: [dish("Paella", "海鲜饭")])]),
        ]))
        let withWeekend = MealTimeline(weeks: [week], preferences: MenuPreferences(), calendar: madrid)
        #expect(withWeekend.meals(on: day("2026-12-12")).isEmpty)
        #expect(withWeekend.moment(at: at("2026-12-11", 21)).next?.day == nil)
        #expect(week.rangeLabel(madrid) == "12.07–12.11")
    }

    @Test func showsCurrentMealInsideWindow() {
        let moment = timeline.moment(at: at("2026-12-08", 12, 45))
        #expect(moment.current?.meal.kind == .lunch)
        #expect(moment.current?.day == day("2026-12-08"))
        #expect(moment.current?.start == at("2026-12-08", 13, 5))
        #expect(moment.current?.depart == at("2026-12-08", 13, 8))
    }

    @Test func betweenWindowsPointsToNextMeal() {
        let moment = timeline.moment(at: at("2026-12-08", 14, 30))
        #expect(moment.current == nil)
        #expect(moment.next?.meal.kind == .dinner)
        #expect(moment.next?.start == at("2026-12-08", 19, 8))
    }

    @Test func dinnerWindowEnds() {
        #expect(timeline.moment(at: at("2026-12-08", 20, 9)).current?.meal.kind == .dinner)
        let after = timeline.moment(at: at("2026-12-08", 20, 10))
        #expect(after.current == nil)
        #expect(after.next?.day == day("2026-12-09"))
        #expect(after.next?.meal.kind == .lunch)
    }

    @Test func mealsNotServedAreSkipped() {
        // Friday has no dinner, so after lunch the next meal is nothing in this week.
        let moment = timeline.moment(at: at("2026-12-11", 15))
        #expect(moment.current == nil)
        #expect(moment.next == nil)
        #expect(timeline.meals(on: day("2026-12-11")).map(\.meal.kind) == [.lunch])
    }

    @Test func changeDatesCoverWindowEdges() {
        let now = at("2026-12-08", 10)
        let dates = timeline.changeDates(from: now, horizon: 86_400)
        #expect(dates.first == now)
        #expect(dates.contains(at("2026-12-08", 12, 30)))
        #expect(dates.contains(at("2026-12-08", 14)))
        #expect(dates.contains(at("2026-12-08", 18, 30)))
        #expect(dates.contains(at("2026-12-08", 20, 10)))
        #expect(dates.contains(at("2026-12-09", 0)))
        #expect(dates == dates.sorted())
    }

    @Test func newerWeekWinsForSameDay() {
        var newer = sampleWeek(updatedAt: Date(timeIntervalSince1970: 2_000))
        newer.id = UUID()
        newer.days[1].meals[0].courses[0].dishes = [dish("Sopa", "汤")]
        let merged = MealTimeline(weeks: [sampleWeek(), newer], preferences: MenuPreferences(), calendar: madrid)
        #expect(merged.moment(at: at("2026-12-08", 13)).current?.meal.compactLines.first == "汤")
    }

    @Test func customWindowsApply() {
        var preferences = MenuPreferences()
        preferences.windows[.lunch] = MealWindow(start: ClockTime(13, 30), depart: ClockTime(13, 35), showFrom: ClockTime(13), showUntil: ClockTime(15))
        let custom = MealTimeline(weeks: [sampleWeek()], preferences: preferences, calendar: madrid)
        #expect(custom.moment(at: at("2026-12-08", 12, 45)).current == nil)
        #expect(custom.moment(at: at("2026-12-08", 14, 30)).current?.meal.kind == .lunch)
    }

    @Test func skippedAndDeletedWeeksAreIgnored() {
        var skipped = sampleWeek()
        skipped.skipped = true
        #expect(MealTimeline(weeks: [skipped], preferences: MenuPreferences(), calendar: madrid).occurrences.isEmpty)
    }
    @Test func hiddenMealsAreLeftOut() {
        var preferences = MenuPreferences()
        preferences.windows[.dinner]?.shown = false
        let lunchOnly = MealTimeline(weeks: [sampleWeek()], preferences: preferences, calendar: madrid)
        #expect(lunchOnly.meals(on: day("2026-12-08")).map(\.meal.kind) == [.lunch])
        // Breakfast is off unless switched on.
        #expect(MenuPreferences().shownMeals == [.lunch, .dinner])
    }
}

@Suite struct PreferenceTests {
    @Test func firstVersionDefaultsAreUpdated() throws {
        let old = #"{"windows": {"lunch": {"start": {"hour": 13, "minute": 0}, "showFrom": {"hour": 12, "minute": 30}, "showUntil": {"hour": 14, "minute": 0}}, "dinner": {"start": {"hour": 19, "minute": 30}, "showFrom": {"hour": 19, "minute": 0}, "showUntil": {"hour": 21, "minute": 0}}, "breakfast": {"start": {"hour": 8, "minute": 0}, "showFrom": {"hour": 7, "minute": 30}, "showUntil": {"hour": 9, "minute": 30}}}, "showOriginal": true}"#
        let preferences = try JSONDecoder().decode(MenuPreferences.self, from: Data(old.utf8))
        #expect(preferences.window(.lunch) == MealWindow.defaults(.lunch))
        #expect(!preferences.isShown(.breakfast))
        // A time the user changed is kept, and the new switches take their defaults.
        let dinner = preferences.window(.dinner)
        #expect(dinner.start == ClockTime(19, 30))
        #expect(dinner.depart == ClockTime(19, 33))
        #expect(dinner.alarm && dinner.shown)
        #expect(preferences.showOriginal)
        #expect(preferences.theme == .teal)
        // Once saved in the new format, choices stay as they are.
        var changed = preferences
        changed.windows[.breakfast]?.shown = true
        changed.windows[.lunch]?.alarm = false
        let again = try JSONDecoder().decode(MenuPreferences.self, from: JSONEncoder().encode(changed))
        #expect(again.isShown(.breakfast))
        #expect(!again.window(.lunch).alarm)
    }
}

@Suite struct AlarmTests {
    let preferences = MenuPreferences()

    @Test func ringsForServedMealsAhead() {
        let alarms = AlarmPlanner.plan(now: at("2026-12-08", 14, 5), weeks: [sampleWeek()], preferences: preferences, calendar: madrid, days: 4)
        // Tuesday to Friday: Tuesday lunch is over and Friday has no dinner.
        #expect(alarms.first?.fireDate == at("2026-12-08", 19, 8))
        #expect(alarms.first?.showFrom == at("2026-12-08", 18, 30))
        #expect(alarms.allSatisfy { $0.rings && $0.pins })
        #expect(alarms.first?.depart == at("2026-12-08", 19, 10))
        #expect(alarms.first?.windowEnd == at("2026-12-08", 20, 10))
        #expect(alarms.count == 6)
        #expect(alarms.first { $0.kind == .lunch }?.lines.first == "炖小扁豆")
        #expect(alarms.first { $0.kind == .lunch }?.groups == [["炖小扁豆"], ["比斯开式鳕鱼", "肉酱千层面"]])
    }

    @Test func followsTheMenuAndTheSwitches() {
        let friday = AlarmPlanner.plan(now: at("2026-12-11", 8), weeks: [sampleWeek()], preferences: preferences, calendar: madrid, days: 1)
        // Friday dinner is not served.
        #expect(friday.map(\.kind) == [.lunch])
        var custom = preferences
        custom.windows[.lunch]?.alarmDays = [.monday, .tuesday, .wednesday]
        let noLunch = AlarmPlanner.plan(now: at("2026-12-10", 8), weeks: [sampleWeek()], preferences: custom, calendar: madrid, days: 2)
        #expect(noLunch.map(\.kind) == [.dinner])
        custom.windows[.dinner]?.alarm = false
        #expect(AlarmPlanner.plan(now: at("2026-12-10", 8), weeks: [sampleWeek()], preferences: custom, calendar: madrid, days: 2).isEmpty)
    }

    @Test func unknownDaysStillRingButWeekendsAndSkippedWeeksDoNot() {
        // Saturday and Sunday have no meals; next Monday has no menu yet:
        // both its meals ring, with no dishes.
        let ahead = AlarmPlanner.plan(now: at("2026-12-12", 8), weeks: [sampleWeek()], preferences: preferences, calendar: madrid, days: 3)
        #expect(ahead.map(\.kind) == [.lunch, .dinner])
        #expect(ahead.allSatisfy { $0.day == day("2026-12-14") && $0.lines.isEmpty })
        var saturdays = preferences
        saturdays.mealDays.insert(.saturday)
        #expect(AlarmPlanner.plan(now: at("2026-12-12", 8), weeks: [sampleWeek()], preferences: saturdays, calendar: madrid, days: 1).count == 2)
        var skipped = sampleWeek()
        skipped.skipped = true
        #expect(AlarmPlanner.plan(now: at("2026-12-08", 8), weeks: [skipped], preferences: preferences, calendar: madrid, days: 3).isEmpty)
    }

    @Test func missedMealsAndAwayDoNotRing() {
        let missed: Set<String> = [PlannedAlarm.occurrenceID(day("2026-12-10"), .lunch)]
        let alarms = AlarmPlanner.plan(now: at("2026-12-10", 8), weeks: [sampleWeek()], preferences: preferences, calendar: madrid, days: 1, missed: missed)
        #expect(alarms.map(\.kind) == [.dinner])
        #expect(AlarmPlanner.plan(now: at("2026-12-10", 8), weeks: [sampleWeek()], preferences: preferences, calendar: madrid, away: true).isEmpty)
    }

    @Test func aMealUnderWayStaysPinnedButNoLongerRings() {
        let alarms = AlarmPlanner.plan(now: at("2026-12-08", 13, 20), weeks: [sampleWeek()], preferences: preferences, calendar: madrid, days: 1)
        let lunch = alarms.first { $0.kind == .lunch }
        #expect(lunch?.pins == true)
        #expect(lunch?.rings == false)
        var quiet = preferences
        quiet.windows[.dinner]?.ring = false
        let dinner = AlarmPlanner.plan(now: at("2026-12-08", 8), weeks: [sampleWeek()], preferences: quiet, calendar: madrid, days: 1)
            .first { $0.kind == .dinner }
        #expect(dinner?.rings == false)
        #expect(dinner?.pins == true)
        quiet.windows[.dinner]?.pin = false
        #expect(!AlarmPlanner.plan(now: at("2026-12-08", 8), weeks: [sampleWeek()], preferences: quiet, calendar: madrid, days: 1)
            .contains { $0.kind == .dinner })
    }

    @Test func occurrenceIDsRoundTripAndOldOnesArePruned() {
        let id = PlannedAlarm.occurrenceID(day("2026-12-10"), .dinner)
        #expect(PlannedAlarm.occurrence(id)?.kind == .dinner)
        #expect(PlannedAlarm.occurrence(id)?.day == day("2026-12-10"))
        #expect(PlannedAlarm.occurrence("nonsense") == nil)
        let kept = MissedMeals.pruned([id, PlannedAlarm.occurrenceID(day("2026-12-08"), .lunch)], today: day("2026-12-09"))
        #expect(kept == [id])
    }

    @Test func identitiesAreStable() {
        let first = PlannedAlarm.identity(day("2026-12-10"), .lunch)
        #expect(first == PlannedAlarm.identity(day("2026-12-10"), .lunch))
        #expect(first != PlannedAlarm.identity(day("2026-12-10"), .dinner))
        #expect(first != PlannedAlarm.identity(day("2026-12-11"), .lunch))
        #expect(first.uuidString.count == 36)
    }
}

@Suite struct NagTests {
    let settings = NagSettings()

    @Test func startsFridayEveningForNextWeek() {
        let now = at("2026-12-11", 17)
        let plan = NagPlanner.plan(now: now, weeks: [sampleWeek()], settings: settings, calendar: madrid)
        #expect(plan.first?.date == at("2026-12-11", 18))
        #expect(plan.first?.targetWeek == day("2026-12-14"))
        #expect(plan.dropFirst().first?.date == at("2026-12-12", 12))
        #expect(plan.dropFirst(2).first?.date == at("2026-12-12", 17))
        #expect(NagPlanner.title(for: day("2026-12-14"), now: at("2026-12-11", 18), calendar: madrid) == "该拍下周菜单了")
    }

    @Test func receivingTheMenuCancelsReminders() {
        let now = at("2026-12-11", 17)
        let plan = NagPlanner.plan(now: now, weeks: [sampleWeek(), sampleWeek("2026-12-14")], settings: settings, calendar: madrid)
        #expect(plan.allSatisfy { $0.targetWeek >= day("2026-12-21") })
        #expect(plan.first?.date == at("2026-12-18", 18))
    }

    @Test func skippingAWeekCancelsReminders() {
        var skipped = WeekMenu(weekStart: day("2026-12-14"), days: [])
        skipped.skipped = true
        let plan = NagPlanner.plan(now: at("2026-12-11", 17), weeks: [sampleWeek(), skipped], settings: settings, calendar: madrid)
        #expect(!plan.contains { $0.targetWeek == day("2026-12-14") })
    }

    @Test func currentWeekGivesWayToNextWeek() {
        // Nothing imported at all: this week's reminders stop once next week's begin.
        let plan = NagPlanner.plan(now: at("2026-12-09", 9), weeks: [], settings: settings, calendar: madrid)
        #expect(plan.first?.date == at("2026-12-09", 12))
        #expect(plan.first?.targetWeek == day("2026-12-07"))
        let fridayEvening = plan.first { $0.date == at("2026-12-11", 18) }
        #expect(fridayEvening?.targetWeek == day("2026-12-14"))
        #expect(!plan.contains { $0.targetWeek == day("2026-12-07") && $0.date > at("2026-12-11", 18) })
        #expect(Set(plan.map(\.date)).count == plan.count)
        #expect(NagPlanner.title(for: day("2026-12-07"), now: at("2026-12-09", 12), calendar: madrid) == "本周菜单还没导入")
    }

    @Test func respectsLimitAndDisabled() {
        #expect(NagPlanner.plan(now: at("2026-12-09", 9), weeks: [], settings: settings, calendar: madrid, limit: 5).count == 5)
        var off = settings
        off.enabled = false
        #expect(NagPlanner.plan(now: at("2026-12-09", 9), weeks: [], settings: off, calendar: madrid).isEmpty)
    }

    @Test func identifiersAreUnique() {
        let plan = NagPlanner.plan(now: at("2026-12-09", 9), weeks: [], settings: settings, calendar: madrid)
        #expect(Set(plan.map(\.identifier)).count == plan.count)
        #expect(plan.allSatisfy { $0.identifier.hasPrefix(NagPlanner.identifierPrefix) })
    }
}
