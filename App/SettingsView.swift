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

            Section("用餐时间") {
                ForEach(MealKind.allCases) { kind in
                    NavigationLink {
                        MealWindowEditor(kind: kind)
                    } label: {
                        let window = model.preferences.window(kind)
                        LabeledContent {
                            Text("\(window.start.description) · 显示 \(window.showFrom.description)–\(window.showUntil.description)")
                                .monospacedDigit()
                        } label: {
                            Label(kind.chinese, systemImage: kind.symbol)
                        }
                    }
                }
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
        Form {
            Section {
                DatePicker("开饭", selection: clockBinding(binding(\.start)), displayedComponents: .hourAndMinute)
                DatePicker("开始显示", selection: clockBinding(binding(\.showFrom)), displayedComponents: .hourAndMinute)
                DatePicker("停止显示", selection: clockBinding(binding(\.showUntil)), displayedComponents: .hourAndMinute)
            } footer: {
                Text("在“开始显示”到“停止显示”之间，小组件显示这顿的菜；之后自动切换。")
            }
            Section {
                Button("恢复默认") {
                    model.updatePreferences { $0.windows[kind] = MealWindow.defaults(kind) }
                }
            }
        }
        .navigationTitle(kind.chinese)
    }

    private func binding(_ keyPath: WritableKeyPath<MealWindow, ClockTime>) -> Binding<ClockTime> {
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
