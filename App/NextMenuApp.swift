import BackgroundTasks
import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

@main
struct NextMenuApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    nonisolated static let refreshTask = "com.atlanyuey.nextmenu.refresh"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { model.open($0) }
                .onReceive(NotificationCenter.default.publisher(for: .scanRequested)) { _ in
                    model.consumeScanIntent()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.becameActive()
            case .background: Task { await Self.scheduleRefresh() }
            default: break
            }
        }
        .backgroundTask(.appRefresh(Self.refreshTask)) {
            await AppModel.shared.backgroundRefresh()
            await Self.scheduleRefresh()
        }
    }

    /// Wakes the app a few times a day so iCloud changes from the other
    /// device reach the widgets and reminders even if the app is not opened.
    @concurrent
    static func scheduleRefresh() async {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? await BGTaskScheduler.shared.submitTaskRequest(request)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        AppModel.shared.start()
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let week = response.notification.request.content.userInfo[NagScheduler.weekKey] as? String
        await MainActor.run {
            AppModel.shared.handleNotification(action: action, week: week)
        }
    }
}
