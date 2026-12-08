import SwiftUI

struct WeeksView: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false

    var body: some View {
        List {
            if let missing = model.missingWeek {
                Section {
                    MissingWeekCard(weekStart: missing)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                ForEach(model.library.visible) { week in
                    NavigationLink(value: week.weekStart) {
                        WeekRow(week: week)
                    }
                    .swipeActions {
                        Button("删除", systemImage: "trash", role: .destructive) { model.delete(week.weekStart) }
                    }
                }
            } footer: {
                if model.library.visible.isEmpty {
                    Text("拍下的菜单会按周列在这里。")
                }
            }
        }
        .navigationTitle("菜单")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("从文件导入", systemImage: "square.and.arrow.down") { importing = true }
                    if !model.library.visible.isEmpty {
                        ShareLink(item: ArchiveFile(archive: model.archive(for: model.library.visible.filter { !$0.skipped }), name: "全部菜单"),
                                  preview: SharePreview("全部菜单", image: Image(systemName: "calendar"))) {
                            Label("导出全部菜单", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Label("导入导出", systemImage: "arrow.up.arrow.down")
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("拍菜单", systemImage: "camera.viewfinder") { model.requestScan() }
                    .buttonStyle(.glassProminent)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.nextMenuArchive, .json]) { result in
            if case .success(let url) = result { model.open(url) }
        }
    }
}

struct WeekRow: View {
    var week: WeekMenu
    @Environment(AppModel.self) private var model

    var body: some View {
        let thisMonday = model.thisMonday
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(week.rangeLabel(model.calendar)).font(.headline)
                    if week.weekStart == thisMonday {
                        tag("本周", .green)
                    } else if week.weekStart == model.nextMonday {
                        tag("下周", .blue)
                    }
                }
                if week.skipped {
                    Text("这周不需要菜单").font(.caption).foregroundStyle(.secondary)
                } else {
                    let days = week.days.filter { model.preferences.serves($0.date, calendar: model.calendar) && !$0.servedMeals.isEmpty }
                    Text("\(days.count) 天 · " + (days.first?.servedMeals.first?.compactLines.first ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .opacity(week.weekStart < thisMonday ? 0.6 : 1)
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: .capsule)
            .foregroundStyle(color)
    }
}

struct WeekDetailView: View {
    var weekStart: DayStamp
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var editing: WeekMenu?
    @State private var confirmDelete = false
    @State private var poster: Image?

    var body: some View {
        Group {
            if let week = model.library.week(weekStart) {
                content(week)
            } else {
                ContentUnavailableView("这周的菜单已删除", systemImage: "calendar.badge.minus")
            }
        }
        .sheet(item: $editing) { week in
            WeekEditorSheet(week: week, title: "编辑菜单")
        }
    }

    /// Served meals the person has not switched off.
    private func shownMeals(_ day: DayMenu) -> [Meal] {
        guard model.preferences.serves(day.date, calendar: model.calendar) else { return [] }
        return day.servedMeals.filter { model.preferences.isShown($0.kind) }
    }

    private func content(_ week: WeekMenu) -> some View {
        List {
            if week.skipped {
                Section {
                    Label("这周标记为不需要菜单，不会再提醒。", systemImage: "moon.zzz")
                    Button("恢复提醒") { model.unskip(week.weekStart) }
                }
            }
            ForEach(week.days.filter { !shownMeals($0).isEmpty }) { day in
                Section(DayText.full(day.date, calendar: model.calendar)) {
                    ForEach(shownMeals(day)) { meal in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(meal.kind.chinese, systemImage: meal.kind.symbol)
                                .font(.headline)
                                .foregroundStyle(.tint)
                            CourseRows(meal: meal, showOriginal: model.preferences.showOriginal)
                                .font(.subheadline)
                        }
                        .padding(.vertical, 4)
                    }
                    let closed = day.meals.filter { !$0.served && model.preferences.isShown($0.kind) }
                    if !closed.isEmpty {
                        Text("不供应：" + closed.map(\.kind.chinese).joined(separator: "、"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !week.source.isEmpty {
                Section {
                    LabeledContent("来源", value: week.source)
                    LabeledContent("更新于", value: week.updatedAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
        .navigationTitle(week.rangeLabel(model.calendar))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑", systemImage: "pencil") { editing = week }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ShareLink(item: ArchiveFile(archive: model.archive(for: [week]), name: "菜单 \(week.weekStart.string)"),
                              preview: SharePreview("菜单 \(week.rangeLabel(model.calendar))", image: Image(systemName: "fork.knife"))) {
                        Label("发送菜单文件（隔空投送）", systemImage: "airplayaudio")
                    }
                    if let poster {
                        ShareLink(item: poster, preview: SharePreview("菜单图片", image: poster)) {
                            Label("分享为图片", systemImage: "photo")
                        }
                    }
                    ShareLink(item: MenuText.week(week, calendar: model.calendar, showOriginal: model.preferences.showOriginal)) {
                        Label("分享为文字", systemImage: "text.alignleft")
                    }
                    Divider()
                    if !week.skipped {
                        Button("这周不需要菜单", systemImage: "moon.zzz") { model.skip(week.weekStart) }
                    }
                    Button("删除这周", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Label("更多", systemImage: "square.and.arrow.up")
                }
            }
        }
        .confirmationDialog("删除 \(week.rangeLabel(model.calendar)) 的菜单？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                model.delete(week.weekStart)
                dismiss()
            }
        } message: {
            Text("开启 iCloud 同步时，其他设备上的这周也会删除。")
        }
        .proximityShare(ArchiveFile(archive: model.archive(for: [week]), name: "菜单 \(week.weekStart.string)"))
        .task(id: week.updatedAt) {
            poster = PosterRenderer.image(for: week, preferences: model.preferences, scale: displayScale)
        }
    }
}
