import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("现在", systemImage: "fork.knife", value: AppTab.today) {
                NavigationStack { TodayView() }
            }
            Tab("菜单", systemImage: "calendar", value: AppTab.weeks) {
                NavigationStack(path: $model.weekPath) {
                    WeeksView()
                        .navigationDestination(for: DayStamp.self) { WeekDetailView(weekStart: $0) }
                }
            }
            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            NextMealAccessory()
        }
        .sheet(item: $model.scanRequest) { request in
            ScanView(initialImages: request.images, source: request.source)
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $model.addMenuShown, onDismiss: { model.performPendingAddAction() }) {
            AddMenuSheet()
        }
        .sheet(item: $model.manualWeek) { week in
            WeekEditorSheet(week: week, title: "手动录入")
        }
        .fileImporter(isPresented: $model.importingFile, allowedContentTypes: [.nextMenuArchive, .json, .image]) { result in
            if case .success(let url) = result { model.open(url) }
        }
        .sheet(item: $model.pendingImport) { pending in
            ImportSheet(archive: pending.archive)
        }
        .overlay(alignment: .top) {
            NoticeBanner()
        }
        .background(ProximityShareAnchor(file: ProximityShare.shared.file))
        .tint(model.preferences.theme.color)
    }
}

/// A compact line above the tab bar: what's for the next meal.
struct NextMealAccessory: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.everyMinute) { context in
            let moment = model.timeline.moment(at: context.date)
            Button {
                model.tab = .today
            } label: {
                if let occurrence = moment.current ?? moment.next {
                    HStack(spacing: 8) {
                        Image(systemName: occurrence.meal.kind.symbol)
                            .foregroundStyle(.tint)
                        Text(moment.current != nil ? "现在 · \(occurrence.meal.kind.chinese)" : "\(DayText.relative(occurrence.day, to: context.date, calendar: model.calendar)) \(occurrence.meal.kind.chinese)")
                            .fontWeight(.semibold)
                        Text(occurrence.meal.compactLines.joined(separator: "、"))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .font(.subheadline)
                    .padding(.horizontal)
                } else {
                    Label("还没有接下来的菜单", systemImage: "camera.viewfinder")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

struct NoticeBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let notice = model.notice {
            Text(notice)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(2.5))
                    withAnimation { model.notice = nil }
                }
                .onTapGesture { withAnimation { model.notice = nil } }
        }
    }
}

/// Confirms an incoming archive before merging it.
struct ImportSheet: View {
    var archive: MenuArchive
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var overwrite = false
    @State private var includeSettings = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(archive.weeks.sorted { $0.weekStart > $1.weekStart }) { week in
                        let local = model.library.week(week.weekStart)
                        HStack {
                            VStack(alignment: .leading) {
                                Text(week.rangeLabel(model.calendar)).font(.headline)
                                Text(week.skipped ? "跳过的一周" : "\(week.days.filter { !$0.servedMeals.isEmpty }.count) 天有菜单")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(local == nil ? "新的" : "已有")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(local == nil ? .green : .orange)
                        }
                    }
                } header: {
                    Text("文件里有 \(archive.weeks.count) 周菜单")
                }
                Section {
                    Toggle("覆盖已有的同一周", isOn: $overwrite)
                    if archive.isFullBackup {
                        Toggle("同时导入设置和识别服务", isOn: $includeSettings)
                    }
                } footer: {
                    Text(overwrite ? "文件里的版本会替换本机的同一周。" : "本机已有的同一周只在文件更新时才会被替换。API Key 不在导出文件里，需要重新填写。")
                }
            }
            .navigationTitle("导入菜单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入", role: .confirm) {
                        model.applyImport(archive, overwrite: overwrite, includeSettings: includeSettings)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
