import SwiftUI
import WidgetKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    @State private var notificationsAllowed = true

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    ServicesView()
                } label: {
                    LabeledContent {
                        Text(model.catalog.chain.first?.name ?? "未设置")
                    } label: {
                        Label("识别服务", systemImage: "sparkles")
                    }
                }
            } footer: {
                Text("按顺序尝试，前一个失败会自动换下一个。")
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("有饭的日子")
                    WeekdayChips(selection: Binding {
                        model.preferences.mealDays
                    } set: { days in
                        guard !days.isEmpty else { return }
                        model.updatePreferences { $0.mealDays = days }
                    }, tint: model.preferences.theme.color)
                }
                ForEach(MealKind.allCases) { kind in
                    NavigationLink {
                        MealWindowEditor(kind: kind)
                    } label: {
                        let window = model.preferences.window(kind)
                        LabeledContent {
                            Text(mealSummary(window))
                                .monospacedDigit()
                        } label: {
                            Label(kind.chinese, systemImage: kind.symbol)
                        }
                    }
                }
            } header: {
                Text("用餐时间与提醒")
            } footer: {
                Text("没选中的日子（默认周六、周日）不显示、不提醒，拍到的菜单里也会去掉。每顿可以单独关掉，或者设定哪几天响闹钟、在锁屏上显示菜单。")
            }

            MealReminderSection()

            Section {
                ThemePicker(selection: preferenceBinding(\.theme))
                Toggle("小组件背景用主题色", isOn: preferenceBinding(\.tintedWidgets))
            } header: {
                Text("外观")
            }

            Section {
                Picker("锁屏小组件", selection: preferenceBinding(\.lockScreenOutside)) {
                    ForEach(OutsideWindowMode.allCases) { Text($0.chinese).tag($0) }
                }
                Picker("主屏幕小组件", selection: preferenceBinding(\.homeScreenOutside)) {
                    ForEach(OutsideWindowMode.allCases) { Text($0.chinese).tag($0) }
                }
                Toggle("同时显示原文", isOn: preferenceBinding(\.showOriginal))
            } header: {
                Text("小组件")
            } footer: {
                Text("用餐时间以外显示什么。不供应的餐不会显示；每个小组件也可以长按单独设置。")
            }

            Section {
                Toggle("在这台设备上提醒", isOn: Binding {
                    model.device.nagsOnThisDevice
                } set: { on in
                    model.device.nagsOnThisDevice = on
                    Task {
                        if on { notificationsAllowed = await model.enableReminders() } else { await model.refreshReminders() }
                    }
                })
                Toggle("催交下周菜单", isOn: nagBinding(\.enabled))
                if model.preferences.nag.enabled {
                    Picker("从哪天开始", selection: nagBinding(\.startWeekday)) {
                        ForEach(Weekday.allCases, id: \.self) { Text($0.chinese).tag($0) }
                    }
                    DatePicker("开始时间", selection: clockBinding(nagBinding(\.startTime)), displayedComponents: .hourAndMinute)
                    ForEach(model.preferences.nag.repeatTimes.indices, id: \.self) { index in
                        DatePicker("之后每天 \(index + 1)", selection: clockBinding(repeatBinding(index)), displayedComponents: .hourAndMinute)
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    model.updatePreferences { $0.nag.repeatTimes.remove(at: index) }
                                }
                            }
                    }
                    if model.preferences.nag.repeatTimes.count < 4 {
                        Button("添加每日提醒时间", systemImage: "plus") {
                            model.updatePreferences { $0.nag.repeatTimes.append(ClockTime(20, 0)) }
                        }
                    }
                    Button("发一条测试提醒", systemImage: "bell") {
                        Task {
                            notificationsAllowed = await model.enableReminders()
                            await NagScheduler.sendTest()
                        }
                    }
                }
                if !notificationsAllowed {
                    Button("通知被关闭了，去系统设置打开") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            } header: {
                Text("提醒")
            } footer: {
                Text("每周从设定时间开始提醒，之后每天按时间重复，直到下周菜单导入或标记为不需要。")
            }

            Section {
                Toggle("iCloud 同步菜单和设置", isOn: Binding { model.device.iCloudSync } set: { model.setICloudSync($0) })
                Toggle("API Key 通过 iCloud 钥匙串同步", isOn: Binding { model.device.keychainSync } set: { model.setKeychainSync($0) })
                LabeledContent("状态", value: model.cloudStatus)
                Button("立即同步", systemImage: "arrow.triangle.2.circlepath") { model.syncNow() }
                    .disabled(!model.device.iCloudSync)
            } header: {
                Text("同步")
            } footer: {
                Text("登录同一个 Apple 账户的 iPhone 和 iPad 会自动同步菜单。API Key 只存在钥匙串里，不会进入导出文件。")
            }

            Section {
                ShareLink(item: ArchiveFile(archive: model.fullBackup(), name: "菜单备份 \(DayStamp(Date(), calendar: model.calendar).string)"),
                          preview: SharePreview("菜单备份", image: Image(systemName: "archivebox"))) {
                    Label("导出备份（菜单 + 设置）", systemImage: "square.and.arrow.up")
                }
                Button("从文件导入", systemImage: "square.and.arrow.down") { importing = true }
            } header: {
                Text("导入导出")
            } footer: {
                Text("导出的 .nextmenu 文件可以隔空投送、用微信等发送，对方用“下一顿”打开即可导入。两台 iPhone 靠近时，菜单详情页会直接通过隔空投送发送当前这周。")
            }

            Section {
                LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                Button("刷新小组件", systemImage: "widget.small") {
                    WidgetCenter.shared.reloadAllTimelines()
                    model.notice = "已刷新小组件"
                }
            }
        }
        .navigationTitle("设置")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.nextMenuArchive, .json]) { result in
            if case .success(let url) = result { model.open(url) }
        }
        .task {
            if model.device.nagsOnThisDevice && model.device.askedForNotifications {
                notificationsAllowed = await NagScheduler.isAuthorized()
            }
        }
    }

    private func mealSummary(_ window: MealWindow) -> String {
        guard window.shown else { return "已关闭" }
        var text = "\(window.start.description) · \(window.showFrom.description)–\(window.showUntil.description)"
        if window.alarm && window.ring { text += " · 闹钟" }
        return text
    }

    private func preferenceBinding<Value: Equatable>(_ keyPath: WritableKeyPath<MenuPreferences, Value>) -> Binding<Value> {
        Binding {
            model.preferences[keyPath: keyPath]
        } set: { value in
            model.updatePreferences { $0[keyPath: keyPath] = value }
        }
    }

    private func nagBinding<Value: Equatable>(_ keyPath: WritableKeyPath<NagSettings, Value>) -> Binding<Value> {
        let nag: WritableKeyPath<MenuPreferences, NagSettings> = \.nag
        return preferenceBinding(nag.appending(path: keyPath))
    }

    private func repeatBinding(_ index: Int) -> Binding<ClockTime> {
        Binding {
            let times = model.preferences.nag.repeatTimes
            return times.indices.contains(index) ? times[index] : ClockTime(12, 0)
        } set: { value in
            model.updatePreferences { preferences in
                if preferences.nag.repeatTimes.indices.contains(index) { preferences.nag.repeatTimes[index] = value }
            }
        }
    }
}

/// Bridges a clock time to DatePicker.
@MainActor
func clockBinding(_ time: Binding<ClockTime>) -> Binding<Date> {
    let calendar = Calendar.menu()
    return Binding {
        time.wrappedValue.on(DayStamp(Date(), calendar: calendar), calendar)
    } set: { date in
        time.wrappedValue = ClockTime(date, calendar: calendar)
    }
}

struct MealWindowEditor: View {
    var kind: MealKind
    @Environment(AppModel.self) private var model

    var body: some View {
        let window = model.preferences.window(kind)
        Form {
            Section {
                Toggle("显示这一顿", isOn: binding(\.shown))
            } footer: {
                Text("关掉后，小组件、今天页和提醒里都不再出现\(kind.chinese)。")
            }
            if window.shown {
                Section {
                    DatePicker("准备（开饭）", selection: clockBinding(binding(\.start)), displayedComponents: .hourAndMinute)
                    DatePicker("出发", selection: clockBinding(binding(\.depart)), displayedComponents: .hourAndMinute)
                    DatePicker("开始显示", selection: clockBinding(binding(\.showFrom)), displayedComponents: .hourAndMinute)
                    DatePicker("停止显示", selection: clockBinding(binding(\.showUntil)), displayedComponents: .hourAndMinute)
                } header: {
                    Text("时间")
                } footer: {
                    Text("在“开始显示”到“停止显示”之间，小组件和锁屏显示这顿的菜；之后自动切换。")
                }
                Section {
                    Toggle("提醒", isOn: binding(\.alarm))
                    if window.alarm {
                        Toggle("准备时像闹钟一样响", isOn: binding(\.ring))
                        Toggle("锁屏上显示菜单", isOn: binding(\.pin))
                        WeekdayChips(selection: binding(\.alarmDays), tint: model.preferences.theme.color,
                                     days: Weekday.allCases.filter { model.preferences.mealDays.contains($0) })
                    }
                } header: {
                    Text("提醒")
                } footer: {
                    Text("闹钟在“准备”时响，按“出发时再响”会在出发时间再响一次。锁屏菜单从“开始显示”起出现，停止闹钟后留到“停止显示”。只在选中的日子提醒。")
                }
            }
            Section {
                Button("恢复默认") {
                    model.updatePreferences { $0.windows[kind] = MealWindow.defaults(kind) }
                }
            }
        }
        .navigationTitle(kind.chinese)
    }

    private func binding<Value: Equatable>(_ keyPath: WritableKeyPath<MealWindow, Value>) -> Binding<Value> {
        Binding {
            model.preferences.window(kind)[keyPath: keyPath]
        } set: { value in
            model.updatePreferences { preferences in
                var window = preferences.window(kind)
                window[keyPath: keyPath] = value
                preferences.windows[kind] = window.sanitized()
            }
        }
    }
}

/// Seven toggles, Monday first.
struct WeekdayChips: View {
    @Binding var selection: Set<Weekday>
    var tint: Color
    var days: [Weekday] = Weekday.allCases

    var body: some View {
        HStack(spacing: 6) {
            ForEach(days, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    if on { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(day.chinese.replacingOccurrences(of: "周", with: ""))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background(Circle().fill(on ? tint : Color(uiColor: .tertiarySystemFill)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.chinese)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

struct ThemePicker: View {
    @Binding var selection: ThemeColor

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 12) {
            ForEach(ThemeColor.allCases) { theme in
                Button {
                    selection = theme
                } label: {
                    Circle()
                        .fill(theme.color.gradient)
                        .frame(width: 34, height: 34)
                        .overlay {
                            if theme == selection {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(3)
                        .overlay(Circle().strokeBorder(theme == selection ? theme.color : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.chinese)
                .accessibilityAddTraits(theme == selection ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

/// Alarms, the Lock Screen menu and staying quiet away from home, on this device.
struct MealReminderSection: View {
    @Environment(AppModel.self) private var model
    @State private var locating = false
    @State private var locationNote: String?
    @State private var home = HomePlace.load()

    var body: some View {
        Section {
            Toggle("在这台设备上响铃和显示", isOn: Binding {
                model.device.mealRemindersOnThisDevice
            } set: { on in
                model.setMealReminders(on)
            })
            if model.device.mealRemindersOnThisDevice {
                if model.alarmAccess == .denied {
                    Button("闹钟权限被关闭了，去系统设置打开") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Toggle("只在宿舍时提醒", isOn: Binding {
                    model.device.onlyAtHome
                } set: { on in
                    model.setOnlyAtHome(on)
                    if !on { home = nil }
                })
                if model.device.onlyAtHome {
                    Button {
                        Task { await setHome() }
                    } label: {
                        HStack {
                            Label(home == nil ? "把现在的位置设为宿舍" : "重新设为现在的位置", systemImage: "location")
                            Spacer()
                            if locating { ProgressView() }
                        }
                    }
                    .disabled(locating)
                    LabeledContent("现在", value: model.away ? "不在宿舍，先不响" : "在宿舍")
                    if let locationNote {
                        Text(locationNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("吃饭闹钟")
        } footer: {
            Text(footer)
        }
        .task {
            if model.device.onlyAtHome, home != nil, !Presence.shared.canWatchInBackground {
                locationNote = "定位权限不是“始终”，App 关着时判断不了是否在宿舍。"
            }
        }
    }

    private var footer: String {
        var text = "用系统的闹钟功能提醒，静音模式和专注模式下也会响，不占“时钟”里的闹钟。"
        if model.device.onlyAtHome {
            text += "\n\n宿舍附近约 150 米算在宿舍。离开时系统会唤醒 App 取消闹钟，回来后再恢复；位置只存在这台设备上。不想给定位权限的话，也可以在“快捷指令”里建“到达/离开”自动化，运行“设置是否在宿舍”。"
        }
        return text
    }

    private func setHome() async {
        locating = true
        defer { locating = false }
        do {
            home = try await Presence.shared.setHomeHere()
            locationNote = Presence.shared.canWatchInBackground
                ? "已记下。离开宿舍后不会再响。"
                : "已记下。但定位权限不是“始终”，App 关着时判断不了，可以在系统设置里改成“始终”。"
            await model.refreshMealReminders()
        } catch {
            locationNote = error.localizedDescription
        }
    }
}
