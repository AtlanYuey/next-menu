import Foundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WidgetKit

/// Settings that belong to this device only.
struct DeviceSettings: Codable, Hashable {
    var iCloudSync = true
    var keychainSync = false
    /// iPads usually sit at home; reminders default to the phone.
    var nagsOnThisDevice = true
    var askedForNotifications = false
    /// Meal alarms and the Lock Screen menu, also phone-only by default.
    var mealRemindersOnThisDevice = true
    var askedForAlarms = false
    /// Stay quiet while away from home (geofence or Shortcuts).
    var onlyAtHome = false

    private static let key = "device.v1"

    init() {}

    private enum CodingKeys: String, CodingKey {
        case iCloudSync, keychainSync, nagsOnThisDevice, askedForNotifications, mealRemindersOnThisDevice, askedForAlarms, onlyAtHome
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        iCloudSync = (try? values.decode(Bool.self, forKey: .iCloudSync)) ?? true
        keychainSync = (try? values.decode(Bool.self, forKey: .keychainSync)) ?? false
        nagsOnThisDevice = (try? values.decode(Bool.self, forKey: .nagsOnThisDevice)) ?? true
        askedForNotifications = (try? values.decode(Bool.self, forKey: .askedForNotifications)) ?? false
        mealRemindersOnThisDevice = (try? values.decode(Bool.self, forKey: .mealRemindersOnThisDevice)) ?? nagsOnThisDevice
        askedForAlarms = (try? values.decode(Bool.self, forKey: .askedForAlarms)) ?? false
        onlyAtHome = (try? values.decode(Bool.self, forKey: .onlyAtHome)) ?? false
    }

    @MainActor
    static func load() -> DeviceSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(DeviceSettings.self, from: data) else {
            var initial = DeviceSettings()
            let phone = UIDevice.current.userInterfaceIdiom != .pad
            initial.nagsOnThisDevice = phone
            initial.mealRemindersOnThisDevice = phone
            return initial
        }
        return value
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

enum AppTab: Hashable {
    case today, weeks, settings
}

/// An archive waiting for the person to confirm the import.
struct PendingImport: Identifiable {
    let id = UUID()
    var archive: MenuArchive
}

@Observable @MainActor
final class AppModel {
    static let shared = AppModel()

    private(set) var library: MenuLibrary
    private(set) var preferences: MenuPreferences
    private(set) var catalog: ServiceCatalog
    var device: DeviceSettings {
        didSet { device.save() }
    }

    var tab: AppTab = .today
    var scanRequest: ScanRequest?
    /// The sheet that asks how to add a menu.
    var addMenuShown = false
    /// What the person picked in that sheet; carried out once it has closed.
    var pendingAddAction: AddMenuAction?
    var importingFile = false
    var manualWeek: WeekMenu?
    var pendingImport: PendingImport?
    var notice: String?
    var weekPath: [DayStamp] = []
    /// Meals the user said they will miss.
    private(set) var missedMeals: Set<String> = ReminderState.missed
    private(set) var away = ReminderState.away
    private(set) var alarmAccess: AlarmAccess = .notDetermined

    @ObservationIgnored private let cloud = CloudSync()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var mealRun: Task<Void, Never>?
    @ObservationIgnored private var planObserver: (any NSObjectProtocol)?

    var calendar: Calendar { .menu() }

    private init() {
        library = SharedStore.loadLibrary()
        preferences = SharedStore.loadPreferences()
        catalog = SharedStore.loadCatalog() ?? .starter
        device = DeviceSettings.load()
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        NagScheduler.registerCategories()
        cloud.onChange = { [weak self] in self?.pullFromCloud() }
        if device.iCloudSync {
            cloud.start()
            pullFromCloud()
        }
        if AppGroup.defaults.bool(forKey: ScanMenuIntent.pendingKey) { consumeScanIntent() }
        planObserver = NotificationCenter.default.addObserver(forName: .mealPlanChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                Task { await AppModel.shared.refreshMealReminders() }
            }
        }
        Presence.shared.onChange = { [weak self] in
            guard let self else { return }
            Task { await self.refreshMealReminders() }
        }
        Task { await Presence.shared.start() }
        let device = device
        Task {
            // Reminders are the point of the app on the phone: ask once, up front.
            if device.nagsOnThisDevice && !device.askedForNotifications {
                _ = await enableReminders()
            }
            if device.mealRemindersOnThisDevice && !device.askedForAlarms {
                _ = await enableMealAlarms()
            }
            await refreshReminders()
        }
    }

    func becameActive() {
        if device.iCloudSync { cloud.synchronize(); pullFromCloud() }
        if AppGroup.defaults.bool(forKey: ScanMenuIntent.pendingKey) { consumeScanIntent() }
        Task { await refreshReminders() }
    }

    func consumeScanIntent() {
        AppGroup.defaults.removeObject(forKey: ScanMenuIntent.pendingKey)
        requestScan()
    }

    func requestScan(images: [UIImage] = [], source: ScanSource = .camera) {
        scanRequest = ScanRequest(images: images, source: images.isEmpty ? source : .given)
    }

    /// Runs the choice made in the add-menu sheet after it has gone away,
    /// since one sheet cannot open while another is closing.
    func performPendingAddAction() {
        guard let action = pendingAddAction else { return }
        pendingAddAction = nil
        switch action {
        case .camera: requestScan(source: .camera)
        case .photos: requestScan(source: .photos)
        case .file: importingFile = true
        case .manual:
            let week = RecognitionContext(now: Date(), calendar: calendar, imageCount: 0).suggestedWeek
            manualWeek = library.week(week) ?? .template(week, calendar: calendar)
        }
    }

    /// Background refresh: pick up iCloud changes, keep reminders and widgets current.
    func backgroundRefresh() async {
        if device.iCloudSync { cloud.synchronize(); pullFromCloud() }
        WidgetCenter.shared.reloadAllTimelines()
        await refreshReminders()
    }

    // MARK: Menus

    var timeline: MealTimeline {
        MealTimeline(weeks: library.visible, preferences: preferences, calendar: calendar)
    }

    var thisMonday: DayStamp { DayStamp(Date(), calendar: calendar).mondayOfWeek(calendar) }
    var nextMonday: DayStamp { thisMonday.adding(days: 7, calendar: calendar) }

    /// The week whose menu is overdue, if any: next week from the nag start on, else this week.
    var missingWeek: DayStamp? {
        let now = Date()
        let covered = Set(library.weeks.filter(\.coversWeek).map(\.weekStart))
        let nagStart = preferences.nag.startTime.on(thisMonday.adding(days: preferences.nag.startWeekday.rawValue - 1, calendar: calendar), calendar)
        if now >= nagStart, !covered.contains(nextMonday) { return nextMonday }
        if !covered.contains(thisMonday) { return thisMonday }
        return nil
    }

    func save(_ week: WeekMenu) {
        library.save(week)
        persistLibrary()
        notice = "已保存 \(week.rangeLabel(calendar)) 的菜单"
    }

    func delete(_ start: DayStamp) {
        library.delete(start)
        persistLibrary()
    }

    func skip(_ start: DayStamp) {
        library.skip(start)
        persistLibrary()
        notice = "\(start.shortLabel) 那周不再提醒"
    }

    func unskip(_ start: DayStamp) {
        guard var week = library.weeks.first(where: { $0.weekStart == start }) else { return }
        week.skipped = false
        if week.isEmptyMenu { library.delete(start) } else { library.save(week) }
        persistLibrary()
    }

    func updatePreferences(_ change: (inout MenuPreferences) -> Void) {
        var copy = preferences
        change(&copy)
        guard copy != preferences else { return }
        copy.updatedAt = Date()
        preferences = copy
        SharedStore.savePreferences(copy)
        WidgetCenter.shared.reloadAllTimelines()
        pushToCloud()
        Task { await refreshReminders() }
    }

    func updateCatalog(_ change: (inout ServiceCatalog) -> Void) {
        var copy = catalog
        change(&copy)
        guard copy != catalog else { return }
        copy.updatedAt = Date()
        catalog = copy
        SharedStore.saveCatalog(copy)
        pushToCloud()
    }

    private func persistLibrary() {
        library.prune(now: Date(), calendar: calendar)
        do {
            try SharedStore.saveLibrary(library)
        } catch {
            notice = "保存失败：\(error.localizedDescription)"
        }
        WidgetCenter.shared.reloadAllTimelines()
        pushToCloud()
        Task { await refreshReminders() }
    }

    // MARK: Reminders

    func refreshReminders() async {
        await NagScheduler.reschedule(weeks: library.weeks, settings: preferences.nag, enabledOnDevice: device.nagsOnThisDevice)
        await refreshMealReminders()
    }

    // MARK: Meal alarms and the Lock Screen menu

    /// The meals to remind about, from now on.
    func mealPlan(now: Date = Date()) -> [PlannedAlarm] {
        let today = DayStamp(now, calendar: calendar)
        let missed = MissedMeals.pruned(ReminderState.missed, today: today)
        if missed != ReminderState.missed { ReminderState.missed = missed }
        missedMeals = missed
        away = ReminderState.away
        guard device.mealRemindersOnThisDevice else { return [] }
        return AlarmPlanner.plan(now: now, weeks: library.weeks, preferences: preferences, calendar: calendar,
                                 missed: missed, away: device.onlyAtHome && away)
    }

    /// Sets alarms and Lock Screen menus to match the plan. Runs one at a time.
    func refreshMealReminders() async {
        let previous = mealRun
        let run = Task { @MainActor in
            await previous?.value
            let now = Date()
            let plan = mealPlan(now: now)
            let theme = preferences.theme
            alarmAccess = await MealReminders.access()
            await MealReminders.syncAlarms(plan, theme: theme)
            await MealReminders.syncActivities(plan, theme: theme, now: now)
        }
        mealRun = run
        await run.value
    }

    func enableMealAlarms() async -> AlarmAccess {
        device.askedForAlarms = true
        alarmAccess = await MealReminders.requestAccess()
        return alarmAccess
    }

    func setMealReminders(_ on: Bool) {
        device.mealRemindersOnThisDevice = on
        Task {
            if on { _ = await enableMealAlarms() }
            await refreshMealReminders()
        }
    }

    func isMissed(_ occurrence: String) -> Bool { missedMeals.contains(occurrence) }

    func skipMeal(_ occurrence: String) async {
        await MealSkipping.skip(occurrence)
        missedMeals = ReminderState.missed
        await refreshMealReminders()
    }

    func restoreMeal(_ occurrence: String) async {
        ReminderState.unmiss(occurrence)
        MealReminders.forgetPinned(occurrence)
        missedMeals = ReminderState.missed
        await refreshMealReminders()
    }

    /// The next meal with a reminder that is still to come.
    func nextRemindedMeal(now: Date = Date()) -> PlannedAlarm? {
        mealPlan(now: now).first { $0.fireDate > now }
    }

    /// Would this meal be reminded about, were it not skipped?
    func remindsAbout(_ occurrence: MealOccurrence) -> Bool {
        guard device.mealRemindersOnThisDevice else { return false }
        let window = preferences.window(occurrence.meal.kind)
        return window.alarm && (window.ring || window.pin) && window.alarmDays.contains(occurrence.day.weekday(calendar))
    }

    func setAway(_ isAway: Bool) {
        ReminderState.away = isAway
        away = isAway
        if !device.onlyAtHome { device.onlyAtHome = true }
    }

    func setOnlyAtHome(_ on: Bool) {
        device.onlyAtHome = on
        if !on {
            Task {
                await Presence.shared.forgetHome()
                await refreshMealReminders()
            }
        } else {
            Task { await refreshMealReminders() }
        }
    }

    func enableReminders() async -> Bool {
        device.askedForNotifications = true
        let granted = await NagScheduler.requestAuthorization()
        await refreshReminders()
        return granted
    }

    func handleNotification(action: String, week: String?) {
        switch action {
        case NagScheduler.skipAction:
            if let week, let start = DayStamp(week) { skip(start) }
        default:
            tab = .today
            requestScan()
        }
    }

    // MARK: iCloud

    func setICloudSync(_ on: Bool) {
        device.iCloudSync = on
        if on {
            cloud.start()
            pullFromCloud()
            pushToCloud()
        } else {
            cloud.stop()
        }
    }

    func setKeychainSync(_ on: Bool) {
        device.keychainSync = on
        KeychainStore.setSynchronizable(on, ids: catalog.services.map(\.id))
    }

    var cloudStatus: String {
        guard device.iCloudSync else { return "已关闭" }
        if FileManager.default.ubiquityIdentityToken == nil { return "未登录 iCloud" }
        if let last = cloud.lastChange { return "已同步 · \(last.formatted(date: .omitted, time: .shortened)) 收到更新" }
        return "已开启"
    }

    func syncNow() {
        guard device.iCloudSync else { return }
        cloud.synchronize()
        pullFromCloud()
        pushToCloud()
        notice = "已与 iCloud 同步"
    }

    private func pullFromCloud() {
        guard device.iCloudSync else { return }
        let result = library.merge(cloud.weeks)
        if result.changed {
            library.prune(now: Date(), calendar: calendar)
            try? SharedStore.saveLibrary(library)
            WidgetCenter.shared.reloadAllTimelines()
            Task { await refreshReminders() }
        }
        if let remote = cloud.preferences, remote.updatedAt > preferences.updatedAt {
            preferences = remote
            SharedStore.savePreferences(remote)
            WidgetCenter.shared.reloadAllTimelines()
            Task { await refreshReminders() }
        }
        if let remote = cloud.catalog, remote.updatedAt > catalog.updatedAt, !remote.services.isEmpty {
            catalog = remote
            SharedStore.saveCatalog(remote)
        }
    }

    private func pushToCloud() {
        guard device.iCloudSync else { return }
        cloud.push(library: library, preferences: preferences, catalog: catalog)
    }

    // MARK: Import and export

    /// Files opened from Files, AirDrop, Messages or another app's "Open in".
    func open(_ url: URL) {
        if url.scheme == AppGroup.urlScheme {
            switch url.host() {
            case "scan": requestScan()
            case "weeks": tab = .weeks
            default: tab = .today
            }
            return
        }
        guard url.isFileURL else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
        if let type, type.conforms(to: .image), !type.conforms(to: .nextMenuArchive) {
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                tab = .today
                requestScan(images: [image])
            }
            return
        }
        do {
            let data = try Data(contentsOf: url)
            receive(data)
        } catch {
            notice = "无法读取文件：\(error.localizedDescription)"
        }
    }

    func receive(_ data: Data) {
        do {
            pendingImport = PendingImport(archive: try MenuArchive.decode(data))
        } catch {
            notice = error.localizedDescription
        }
    }

    func applyImport(_ archive: MenuArchive, overwrite: Bool, includeSettings: Bool) {
        let result = library.merge(archive.weeks, policy: overwrite ? .incomingWins(now: Date()) : .newerWins)
        if includeSettings {
            if var preferences = archive.preferences {
                preferences.updatedAt = Date()
                self.preferences = preferences
                SharedStore.savePreferences(preferences)
            }
            if let services = archive.services, !services.services.isEmpty {
                updateCatalog { catalog in
                    for service in services.services where !catalog.services.contains(where: { $0.id == service.id }) {
                        catalog.services.append(service)
                    }
                }
            }
        }
        persistLibrary()
        var parts: [String] = []
        if result.added > 0 { parts.append("新增 \(result.added) 周") }
        if result.updated > 0 { parts.append("更新 \(result.updated) 周") }
        if result.unchanged > 0 { parts.append("\(result.unchanged) 周已是最新") }
        notice = parts.isEmpty ? "导入完成" : "导入完成：" + parts.joined(separator: "，")
    }

    func archive(for weeks: [WeekMenu]) -> MenuArchive {
        MenuArchive(weeks: weeks)
    }

    func fullBackup() -> MenuArchive {
        MenuArchive(weeks: library.visible, preferences: preferences, services: catalog)
    }
}

struct ScanRequest: Identifiable {
    let id = UUID()
    var images: [UIImage]
    var source: ScanSource = .camera
}

/// Where a scan starts: the camera, the photo library, or images already given.
enum ScanSource: Hashable {
    case camera, photos, given
}

enum AddMenuAction: Hashable {
    case camera, photos, file, manual
}
