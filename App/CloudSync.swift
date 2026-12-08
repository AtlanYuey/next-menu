import Foundation

/// Menus, preferences and the service list (without keys) in iCloud
/// key-value storage. Every week is its own key, so devices merge week by week.
@MainActor
final class CloudSync {
    private let store = NSUbiquitousKeyValueStore.default
    private var observer: (any NSObjectProtocol)?
    var onChange: (@MainActor () -> Void)?
    private(set) var lastChange: Date?

    var isRunning: Bool { observer != nil }

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lastChange = Date()
                self?.onChange?()
            }
        }
        store.synchronize()
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    @discardableResult
    func synchronize() -> Bool { store.synchronize() }

    var weeks: [WeekMenu] {
        store.dictionaryRepresentation.compactMap { key, value in
            guard CloudKeys.week(fromKey: key) != nil else { return nil }
            return CloudKeys.decode(WeekMenu.self, from: value)
        }
    }

    var preferences: MenuPreferences? {
        CloudKeys.decode(MenuPreferences.self, from: store.object(forKey: CloudKeys.preferences))
    }

    var catalog: ServiceCatalog? {
        CloudKeys.decode(ServiceCatalog.self, from: store.object(forKey: CloudKeys.services))
    }

    func push(library: MenuLibrary, preferences: MenuPreferences, catalog: ServiceCatalog) {
        let entries = CloudKeys.weeksToSync(library, now: Date(), calendar: .menu())
        let wanted = Set(entries.map(\.key))
        for (key, data) in entries where store.data(forKey: key) != data {
            store.set(data, forKey: key)
        }
        for key in store.dictionaryRepresentation.keys where CloudKeys.week(fromKey: key) != nil && !wanted.contains(key) {
            store.removeObject(forKey: key)
        }
        if let data = CloudKeys.encode(preferences), store.data(forKey: CloudKeys.preferences) != data {
            store.set(data, forKey: CloudKeys.preferences)
        }
        // A list nobody has edited yet is the built-in one; it is not worth
        // sending, and it must not replace a list saved on another device.
        if catalog.updatedAt > Date(timeIntervalSince1970: 0),
           let data = CloudKeys.encode(catalog), store.data(forKey: CloudKeys.services) != data {
            store.set(data, forKey: CloudKeys.services)
        }
        store.synchronize()
    }
}
