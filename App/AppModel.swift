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

    private static let key = "device.v1"

    @MainActor
    static func load() -> DeviceSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(DeviceSettings.self, from: data) else {
            var initial = DeviceSettings()
            initial.nagsOnThisDevice = UIDevice.current.userInterfaceIdiom != .pad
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
    var pendingImport: PendingImport?
    var notice: String?
    var weekPath: [DayStamp] = []

    @ObservationIgnored private let cloud = CloudSync()
    @ObservationIgnored private var started = false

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
        if device.nagsOnThisDevice && !device.askedForNotifications {
            // Reminders are the point of the app on the phone: ask once, up front.
            Task { _ = await enableReminders() }
        } else {
            Task { await refreshReminders() }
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

    func requestScan(images: [UIImage] = []) {
        scanRequest = ScanRequest(images: images)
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
}
