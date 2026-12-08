import SwiftUI

/// Review and edit a week before saving: fix dates, dishes and translations.
struct WeekEditorSheet: View {
    @State var week: WeekMenu
    var title: String
    var warnings: [String] = []
    var onSaved: (() -> Void)? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReplace = false

    var body: some View {
        NavigationStack {
            WeekEditorForm(week: $week, warnings: warnings)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存", role: .confirm) {
                            if let existing = model.library.week(week.weekStart), existing.id != week.id, !existing.isEmptyMenu {
                                confirmReplace = true
                            } else {
                                commit()
                            }
                        }
                        .disabled(week.normalized().isEmptyMenu)
                    }
                }
                .confirmationDialog("这一周已经有菜单了", isPresented: $confirmReplace, titleVisibility: .visible) {
                    Button("替换为新的菜单", role: .destructive) { commit() }
                } message: {
                    Text("\(week.rangeLabel(model.calendar)) 已保存过菜单，保存后会被替换。")
                }
        }
    }

    private func commit() {
        var copy = week
        copy.skipped = false
        model.save(copy)
        onSaved?()
        dismiss()
    }
}

struct WeekEditorForm: View {
    @Binding var week: WeekMenu
    var warnings: [String]
    @Environment(AppModel.self) private var model

    private var calendar: Calendar { model.calendar }

    var body: some View {
        Form {
            Section {
                DatePicker("这周从", selection: mondayBinding, displayedComponents: .date)
                LabeledContent("范围", value: week.rangeLabel(calendar))
                if !week.source.isEmpty {
                    LabeledContent("来源", value: week.source)
                }
            } footer: {
                Text("识别结果可能有错，请对照照片检查一遍。中文名和原文都可以直接修改。")
            }
            if !warnings.isEmpty {
                Section("识别提示") {
                    ForEach(warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote) }
                }
            }
            ForEach($week.days) { $day in
                Section {
                    ForEach($day.meals) { $meal in
                        MealEditor(meal: $meal) {
                            day.meals.removeAll { $0.id == meal.id }
                        }
                    }
                    let missing = MealKind.allCases.filter { kind in !day.meals.contains { $0.kind == kind } }
                    if !missing.isEmpty {
                        Menu {
                            ForEach(missing) { kind in
                                Button(kind.chinese) {
                                    day.meals.append(Meal(kind: kind, courses: [Course(kind: .main, dishes: [Dish(original: "", chinese: "")])]))
                                    day.meals.sort { $0.kind < $1.kind }
                                }
                            }
                        } label: {
                            Label("添加一餐", systemImage: "plus.circle")
                        }
                    }
                } header: {
                    HStack {
                        Text(DayText.full(day.date, calendar: calendar))
                        Spacer()
                        Button("删除这天", role: .destructive) {
                            week.days.removeAll { $0.date == day.date }
                        }
                        .font(.caption)
                    }
                }
            }
            let missingDays = (0..<7).map { week.weekStart.adding(days: $0, calendar: calendar) }.filter { date in
                model.preferences.serves(date, calendar: calendar) && !week.days.contains { $0.date == date }
            }
            if !missingDays.isEmpty {
                Section {
                    Menu {
                        ForEach(missingDays, id: \.self) { date in
                            Button(DayText.full(date, calendar: calendar)) {
                                week.days.append(DayMenu(date: date, meals: [Meal(kind: .lunch, courses: [Course(kind: .main, dishes: [Dish(original: "", chinese: "")])])]))
                                week.days.sort { $0.date < $1.date }
                            }
                        }
                    } label: {
                        Label("添加一天", systemImage: "calendar.badge.plus")
                    }
                }
            }
        }
    }

    /// Moving the week moves every day with it.
    private var mondayBinding: Binding<Date> {
        Binding {
            week.weekStart.date(calendar, hour: 12)
        } set: { date in
            let monday = DayStamp(date, calendar: calendar).mondayOfWeek(calendar)
            let shift = week.weekStart.days(until: monday, calendar: calendar)
            guard shift != 0 else { return }
            week.weekStart = monday
            for index in week.days.indices {
                week.days[index].date = week.days[index].date.adding(days: shift, calendar: calendar)
            }
        }
    }
}

struct MealEditor: View {
    @Binding var meal: Meal
    var onDelete: () -> Void

    var body: some View {
        HStack {
            Label(meal.kind.chinese, systemImage: meal.kind.symbol)
                .font(.headline)
                .foregroundStyle(.tint)
            Spacer()
            Toggle("供应", isOn: $meal.served)
                .labelsHidden()
            Menu {
                Button("删除这一餐", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        if meal.served {
            ForEach($meal.courses) { $course in
                Picker("类别", selection: $course.kind) {
                    ForEach(CourseKind.allCases) { Text($0.chinese).tag($0) }
                }
                .pickerStyle(.menu)
                .font(.subheadline.weight(.semibold))
                ForEach($course.dishes) { $dish in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("中文菜名", text: $dish.chinese)
                        TextField("原文", text: $dish.original)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textInputAutocapitalization(.sentences)
                    }
                    .swipeActions {
                        Button("删除", systemImage: "trash", role: .destructive) {
                            course.dishes.removeAll { $0.id == dish.id }
                        }
                    }
                }
            }
            Menu {
                ForEach(CourseKind.allCases) { kind in
                    Button(kind.chinese) {
                        if let index = meal.courses.firstIndex(where: { $0.kind == kind }) {
                            meal.courses[index].dishes.append(Dish(original: "", chinese: ""))
                        } else {
                            meal.courses.append(Course(kind: kind, dishes: [Dish(original: "", chinese: "")]))
                            meal.courses.sort { $0.kind < $1.kind }
                        }
                    }
                }
            } label: {
                Label("添加一道菜", systemImage: "plus")
                    .font(.subheadline)
            }
        } else {
            TextField("说明（可选）", text: $meal.note)
                .font(.subheadline)
        }
    }
}
