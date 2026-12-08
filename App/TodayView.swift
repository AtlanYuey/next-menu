import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: WeekMenu?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let timeline = model.timeline
            let moment = timeline.moment(at: context.date)
            let today = DayStamp(context.date, calendar: model.calendar)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let missing = model.missingWeek {
                        MissingWeekCard(weekStart: missing)
                    }
                    if let occurrence = moment.current ?? moment.next {
                        HeroMealCard(occurrence: occurrence, isCurrent: moment.current != nil, now: context.date)
                    } else if timeline.occurrences.isEmpty {
                        ContentUnavailableView {
                            Label("还没有菜单", systemImage: "camera.viewfinder")
                        } description: {
                            Text("拍下食堂的周菜单，自动识别并翻译成中文。")
                        } actions: {
                            Button("拍菜单") { model.requestScan() }
                                .buttonStyle(.glassProminent)
                        }
                        .padding(.top, 40)
                    } else {
                        ContentUnavailableView("接下来没有菜单", systemImage: "fork.knife",
                                               description: Text("下一周的菜单导入后会显示在这里。"))
                    }
                    let upcoming = timeline.upcomingDays(from: today, count: 5)
                    ForEach(upcoming, id: \.self) { day in
                        let meals = timeline.meals(on: day).filter { $0.showUntil > context.date && $0.id != (moment.current ?? moment.next)?.id }
                        if !meals.isEmpty {
                            DaySection(day: day, meals: meals, now: context.date)
                        }
                    }
                }
                .padding()
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
        .navigationTitle("下一顿")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("手动录入本周", systemImage: "square.and.pencil") {
                        editing = model.library.week(model.thisMonday) ?? .template(model.thisMonday, calendar: model.calendar)
                    }
                    Button("手动录入下周", systemImage: "square.and.pencil") {
                        editing = model.library.week(model.nextMonday) ?? .template(model.nextMonday, calendar: model.calendar)
                    }
                } label: {
                    Label("更多", systemImage: "ellipsis")
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("拍菜单", systemImage: "camera.viewfinder") { model.requestScan() }
                    .buttonStyle(.glassProminent)
            }
        }
        .sheet(item: $editing) { week in
            WeekEditorSheet(week: week, title: "手动录入")
        }
    }
}

struct MissingWeekCard: View {
    var weekStart: DayStamp
    @Environment(AppModel.self) private var model

    var body: some View {
        let isNext = weekStart == model.nextMonday
        VStack(alignment: .leading, spacing: 12) {
            Label(isNext ? "下周菜单还没导入" : "本周菜单还没导入", systemImage: "bell.badge")
                .font(.headline)
            Text("\(weekStart.shortLabel) 开始的那周。拍一张照片就行。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button("现在拍", systemImage: "camera.viewfinder") { model.requestScan() }
                        .buttonStyle(.glassProminent)
                    Button("这周不用") { model.skip(weekStart) }
                        .buttonStyle(.glass)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.orange.opacity(0.15)), in: .rect(cornerRadius: 24))
    }
}

struct HeroMealCard: View {
    var occurrence: MealOccurrence
    var isCurrent: Bool
    var now: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(isCurrent ? "现在" : DayText.relative(occurrence.day, to: now, calendar: model.calendar))
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(occurrence.meal.kind.tint.opacity(0.2), in: .capsule)
                Spacer()
                Text(occurrence.start, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .opacity(isCurrent ? 0 : 1)
            }
            MealTitle(kind: occurrence.meal.kind, start: occurrence.start)
                .font(.title2.weight(.bold))
                .foregroundStyle(occurrence.meal.kind.tint)
            CourseRows(meal: occurrence.meal, showOriginal: model.preferences.showOriginal, spacing: 10, titleWidth: 40)
                .font(.body)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(occurrence.meal.kind.tint.opacity(0.12)), in: .rect(cornerRadius: 28))
    }
}

struct DaySection: View {
    var day: DayStamp
    var meals: [MealOccurrence]
    var now: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(DayText.relative(day, to: now, calendar: model.calendar)) · \(DayText.full(day, calendar: model.calendar))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(meals) { occurrence in
                VStack(alignment: .leading, spacing: 6) {
                    MealTitle(kind: occurrence.meal.kind, start: occurrence.start)
                        .font(.headline)
                        .foregroundStyle(occurrence.meal.kind.tint)
                    CourseRows(meal: occurrence.meal, showOriginal: model.preferences.showOriginal)
                        .font(.subheadline)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: .rect(cornerRadius: 20))
            }
        }
    }
}

extension WeekMenu {
    /// An empty week for manual entry: lunch and dinner every day.
    static func template(_ monday: DayStamp, calendar: Calendar) -> WeekMenu {
        WeekMenu(weekStart: monday, days: (0..<7).map { offset in
            DayMenu(date: monday.adding(days: offset, calendar: calendar), meals: [
                Meal(kind: .lunch, courses: []),
                Meal(kind: .dinner, courses: []),
            ])
        }, source: "手动")
    }
}
