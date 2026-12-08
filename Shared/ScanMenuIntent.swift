import AppIntents
import Foundation

extension Notification.Name {
    static let scanRequested = Notification.Name("ScanRequested")
}

/// Opens the app straight into the menu scanner. Used by the Control
/// Center / Lock Screen control, Siri and Shortcuts.
struct ScanMenuIntent: AppIntent {
    static let title: LocalizedStringResource = "拍菜单"
    static let description = IntentDescription("打开相机，拍下这周的菜单。")
    static let supportedModes: IntentModes = .foreground(.immediate)

    static let pendingKey = "pendingScan"

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppGroup.defaults.set(true, forKey: Self.pendingKey)
        NotificationCenter.default.post(name: .scanRequested, object: nil)
        return .result()
    }
}
