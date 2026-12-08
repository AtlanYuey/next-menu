import CoreLocation
import Foundation

/// Where home is. Kept on this device only: never synced or exported.
struct HomePlace: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var radius: Double = 150

    private static let key = "homePlace.v1"

    static func load() -> HomePlace? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HomePlace.self, from: data)
    }

    static func save(_ place: HomePlace?) {
        if let place, let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

enum PresenceError: LocalizedError {
    case noAccess, noFix

    var errorDescription: String? {
        switch self {
        case .noAccess: "没有定位权限。"
        case .noFix: "暂时定不到位置，到窗边或室外再试一次。"
        }
    }
}

/// Watches whether the phone is near home with a geofence, so meal alarms
/// can stay quiet elsewhere. The system wakes the app when the phone enters
/// or leaves the circle; nothing else about location is read or kept.
@MainActor
final class Presence {
    static let shared = Presence()
    nonisolated static let homeID = "home"

    private let manager = CLLocationManager()
    private var monitor: CLMonitor?
    private var listener: Task<Void, Never>?
    /// Called after home was entered or left.
    var onChange: (() -> Void)?

    var authorization: CLAuthorizationStatus { manager.authorizationStatus }

    var canWatchInBackground: Bool { manager.authorizationStatus == .authorizedAlways }

    /// Asks for location while using the app, then for "always", which the
    /// geofence needs to work with the app closed.
    func requestAccess() async -> CLAuthorizationStatus {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            await wait(upTo: 120) { $0 == .notDetermined }
        }
        if manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
            await wait(upTo: 20) { $0 == .authorizedWhenInUse }
        }
        return manager.authorizationStatus
    }

    private func wait(upTo seconds: Double, while condition: (CLAuthorizationStatus) -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while condition(manager.authorizationStatus), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// Takes the current position as home and starts watching it.
    func setHomeHere() async throws -> HomePlace {
        let status = await requestAccess()
        guard status == .authorizedAlways || status == .authorizedWhenInUse else { throw PresenceError.noAccess }
        guard let fix = await Self.currentCoordinate() else { throw PresenceError.noFix }
        let place = HomePlace(latitude: fix.latitude, longitude: fix.longitude)
        HomePlace.save(place)
        await watch(place, replacing: true)
        update(atHome: true)
        return place
    }

    /// Starts watching home, if one is set. Called at every launch, which is
    /// also how geofence events reach a closed app.
    func start() async {
        guard let place = HomePlace.load() else { return }
        await watch(place, replacing: false)
    }

    func forgetHome() async {
        HomePlace.save(nil)
        if let monitor { await monitor.remove(Self.homeID) }
        update(atHome: true)
    }

    private func watch(_ place: HomePlace, replacing: Bool) async {
        let monitor: CLMonitor
        if let existing = self.monitor {
            monitor = existing
        } else {
            monitor = await CLMonitor("presence")
            self.monitor = monitor
        }
        let exists = await monitor.identifiers.contains(Self.homeID)
        if replacing || !exists {
            if exists { await monitor.remove(Self.homeID) }
            let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            await monitor.add(CLMonitor.CircularGeographicCondition(center: center, radius: place.radius),
                              identifier: Self.homeID, assuming: .satisfied)
        }
        if listener == nil {
            listener = Task {
                await Self.listen(to: monitor) { atHome in
                    await Presence.shared.update(atHome: atHome)
                }
            }
        }
    }

    @concurrent
    nonisolated private static func listen(to monitor: CLMonitor, _ handle: @escaping @Sendable (Bool) async -> Void) async {
        do {
            for try await event in await monitor.events where event.identifier == homeID {
                switch event.state {
                case .satisfied: await handle(true)
                case .unsatisfied: await handle(false)
                default: break
                }
            }
        } catch {}
    }

    private func update(atHome: Bool) {
        guard ReminderState.away == atHome else { return }
        ReminderState.away = !atHome
        onChange?()
    }

    /// One reasonably accurate position, or nil after 20 seconds.
    @concurrent
    nonisolated static func currentCoordinate() async -> CLLocationCoordinate2D? {
        await withTaskGroup(of: CLLocationCoordinate2D?.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let location = update.location, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 150 {
                            return location.coordinate
                        }
                    }
                } catch {}
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(20))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
