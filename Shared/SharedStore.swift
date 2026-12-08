import Foundation
import UniformTypeIdentifiers

/// Identifiers shared by the app and its widgets.
enum AppGroup {
    static let identifier = "group.com.atlanyuey.nextmenu"
    static let urlScheme = "nextmenu"

    static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            ?? URL.applicationSupportDirectory
    }

    static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }
}

enum WidgetKinds {
    static let meal = "MealWidget"
    static let scanControl = "ScanControl"
}

extension UTType {
    static let nextMenuArchive = UTType(exportedAs: "com.atlanyuey.nextmenu.archive", conformingTo: .json)
}

/// Storage readable by the widget extension. The app is the only writer.
enum SharedStore {
    private static let preferencesKey = "preferences.v1"
    private static let catalogKey = "services.v1"

    static var libraryURL: URL {
        AppGroup.containerURL.appending(path: "menus.json", directoryHint: .notDirectory)
    }

    static func loadLibrary() -> MenuLibrary {
        guard let data = try? Data(contentsOf: libraryURL),
              let library = try? MenuCoding.decoder().decode(MenuLibrary.self, from: data) else {
            return MenuLibrary()
        }
        return library
    }

    static func saveLibrary(_ library: MenuLibrary) throws {
        let directory = libraryURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try MenuCoding.encoder().encode(library)
        // Lock Screen widgets read the file while the device is locked.
        try data.write(to: libraryURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func loadPreferences() -> MenuPreferences {
        guard let data = AppGroup.defaults.data(forKey: preferencesKey),
              let value = try? MenuCoding.decoder().decode(MenuPreferences.self, from: data) else {
            return MenuPreferences()
        }
        return value
    }

    static func savePreferences(_ preferences: MenuPreferences) {
        guard let data = try? MenuCoding.encoder().encode(preferences) else { return }
        AppGroup.defaults.set(data, forKey: preferencesKey)
    }

    static func loadCatalog() -> ServiceCatalog? {
        guard let data = AppGroup.defaults.data(forKey: catalogKey) else { return nil }
        return try? MenuCoding.decoder().decode(ServiceCatalog.self, from: data)
    }

    static func saveCatalog(_ catalog: ServiceCatalog) {
        guard let data = try? MenuCoding.encoder().encode(catalog) else { return }
        AppGroup.defaults.set(data, forKey: catalogKey)
    }
}
