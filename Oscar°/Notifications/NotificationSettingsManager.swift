import ActivityKit
import CoreLocation
import Foundation
import OSLog
import OpenAPIRuntime
import OpenAPIURLSession
import SwiftUI
import UIKit
import UserNotifications

let notificationLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Oscar", category: "Notifications")

@MainActor
@Observable
final class NotificationSettingsManager: NSObject {
    static let shared = NotificationSettingsManager()

    private(set) var enabled: Bool
    private(set) var rainAlertsEnabled: Bool
    private(set) var weatherAlertsEnabled: Bool
    private(set) var liveRainStatusEnabled: Bool
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    private(set) var notificationPlace: CLLocationCoordinate2D? = nil
    var openedLink: URL?

    private let baseURL = URL(string: radarBaseURL)!
    let keychain = KeychainStore(service: (Bundle.main.bundleIdentifier ?? "Oscar") + ".notifications")
    @ObservationIgnored lazy var oscarNotifications: Client = Client(
        serverURL: baseURL,
        transport: URLSessionTransport(),
        middlewares: APIClient.stagingMiddlewares + [
            ContactIdentityMiddleware(),
            BearerAuthMiddleware { [keychain, subscriptionApiKey = apiKeyKey] in
                keychain.load(key: subscriptionApiKey)
            },
        ]
    )
    let locationService = LocationService.shared

    let rainAlertsEnabledKey = "notificationRainAlertsEnabled"
    let weatherAlertsEnabledKey = "notificationWeatherAlertsEnabled"
    let liveRainStatusEnabledKey = "notificationLiveRainStatusEnabled"
    let cachedDeviceTokenKey = "rainAlertDeviceToken"
    let lastSentDeviceTokenKey = "rainAlertLastSentDeviceToken"
    let subscriptionKey = "rainAlertSubscriptionId"
    let apiKeyKey = "rainAlertApiKey"
    let lastSentStateKey = "notificationLastSentState"
    let installationRegistrationCompletedKey = "notificationInstallationRegistrationCompleted"
    let liveActivityPushToStartTokenKey = "notificationLiveActivityPushToStartToken"
    let syncedLiveActivityPushToStartTokenKey = "notificationSyncedLiveActivityPushToStartToken"
    let pendingLiveActivityReportsKey = "notificationPendingLiveActivityReports"
    let notificationPlaceLatitudeKey = "notificationPlaceLatitude"
    let notificationPlaceLongitudeKey = "notificationPlaceLongitude"
    @ObservationIgnored private var subscriptionSyncTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSyncRequested = false
    @ObservationIgnored private var pendingSyncForceRegister = false
    @ObservationIgnored var liveActivityFlushInProgress = false
    @ObservationIgnored var liveActivityFlushRequested = false
    @ObservationIgnored var liveActivityReregistrationAttempted = false

    private override init() {
        let defaults = UserDefaults.standard
        let storedRainAlertsEnabled = defaults.bool(forKey: rainAlertsEnabledKey)
        let storedWeatherAlertsEnabled = defaults.bool(forKey: weatherAlertsEnabledKey)

        rainAlertsEnabled = storedRainAlertsEnabled
        weatherAlertsEnabled = storedWeatherAlertsEnabled
        let storedLiveRainStatusEnabled = defaults.bool(forKey: liveRainStatusEnabledKey) && RainRadarLiveActivityManager.isSupported
        liveRainStatusEnabled = storedLiveRainStatusEnabled
        enabled = storedRainAlertsEnabled || storedWeatherAlertsEnabled || storedLiveRainStatusEnabled
        super.init()
        if let latitude = defaults.object(forKey: notificationPlaceLatitudeKey) as? Double,
           let longitude = defaults.object(forKey: notificationPlaceLongitudeKey) as? Double {
            notificationPlace = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }

    func configureOnLaunch() async {
        UNUserNotificationCenter.current().delegate = self
        notificationLogger.info("Lifecycle: configureOnLaunch started; enabled=\(self.enabled, privacy: .public) storedCredentials=\(self.hasStoredSubscriptionCredentials, privacy: .public)")

        await refreshAuthorizationStatus()

        if liveRainStatusEnabled {
            UserDefaults.standard.removeObject(forKey: syncedLiveActivityPushToStartTokenKey)
        }

        if enabled || hasStoredSubscriptionCredentials {
            notificationLogger.info("Lifecycle: launch prerequisites satisfied; registering for remote notifications")
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            notificationLogger.info("Lifecycle: launch skipped APNs registration; authorization=\(self.authorizationStatus.debugName, privacy: .public) enabled=\(self.enabled, privacy: .public) storedCredentials=\(self.hasStoredSubscriptionCredentials, privacy: .public)")
        }

        await RainRadarLiveActivityManager.shared.reconcile()
        await flushPendingLiveActivityReports()
    }

    func handleForeground() async {
        await RainRadarLiveActivityManager.shared.reconcile()
        await flushPendingLiveActivityReports()
    }

    func setRainAlertsEnabled(_ enabled: Bool) async -> Bool {
        notificationLogger.info("Lifecycle: setRainAlertsEnabled requested -> \(enabled, privacy: .public)")
        if enabled {
            guard await ensureNotificationAuthorization() else {
                notificationLogger.info("Lifecycle: rain alerts enable rejected; authorization=\(self.authorizationStatus.debugName, privacy: .public)")
                setRainAlertsEnabledLocally(false)
                refreshEnabledState()
                return false
            }

            setRainAlertsEnabledLocally(true)
            refreshEnabledState()
            notificationLogger.info("Lifecycle: rain alerts enabled locally; registerForRemoteNotifications")
            UIApplication.shared.registerForRemoteNotifications()
            return true
        }

        setRainAlertsEnabledLocally(false)
        refreshEnabledState()
        notificationLogger.info("Lifecycle: rain alerts disabled locally; syncing subscription")
        await syncSubscriptionForCurrentState(forceRegister: false)
        return true
    }

    func setWeatherAlertsEnabled(_ enabled: Bool) async -> Bool {
        notificationLogger.info("Lifecycle: setWeatherAlertsEnabled requested -> \(enabled, privacy: .public)")
        if enabled {
            guard await ensureNotificationAuthorization() else {
                notificationLogger.info("Lifecycle: weather alerts enable rejected; authorization=\(self.authorizationStatus.debugName, privacy: .public)")
                setWeatherAlertsEnabledLocally(false)
                refreshEnabledState()
                return false
            }

            setWeatherAlertsEnabledLocally(true)
            refreshEnabledState()
            notificationLogger.info("Lifecycle: weather alerts enabled locally; registerForRemoteNotifications")
            UIApplication.shared.registerForRemoteNotifications()
            return true
        }

        setWeatherAlertsEnabledLocally(false)
        refreshEnabledState()
        notificationLogger.info("Lifecycle: weather alerts disabled locally; syncing subscription")
        await syncSubscriptionForCurrentState(forceRegister: false)
        return true
    }

    func setLiveRainStatusEnabled(_ enabled: Bool) async -> Bool {
        notificationLogger.info("Lifecycle: setLiveRainStatusEnabled requested -> \(enabled, privacy: .public)")
        if enabled {
            guard RainRadarLiveActivityManager.isSupported, ActivityAuthorizationInfo().areActivitiesEnabled else {
                notificationLogger.info("Lifecycle: live rain status enable rejected; Live Activities unsupported or disabled in system settings")
                setLiveRainStatusEnabledLocally(false)
                refreshEnabledState()
                return false
            }
            setLiveRainStatusEnabledLocally(true)
            refreshEnabledState()
            notificationLogger.info("Lifecycle: live rain status enabled locally; registerForRemoteNotifications")
            UIApplication.shared.registerForRemoteNotifications()
            return true
        }

        setLiveRainStatusEnabledLocally(false)
        refreshEnabledState()
        await RainRadarLiveActivityManager.shared.endAll()
        await syncSubscriptionForCurrentState(forceRegister: false)
        return true
    }

    func didRegisterForRemoteNotifications(_ tokenData: Data) {
        let token = tokenData.map { String(format: "%02x", $0) }.joined()
        keychain.save(key: cachedDeviceTokenKey, value: token)
        let apnsEnvironment = APNsEnvironment.current()
        notificationLogger.info("Lifecycle: didRegisterForRemoteNotifications succeeded; tokenLength=\(token.count, privacy: .public) apnsEnvironment=\(apnsEnvironment.rawValue, privacy: .public) enabled=\(self.enabled, privacy: .public) storedCredentials=\(self.hasStoredSubscriptionCredentials, privacy: .public)")

        guard enabled || hasStoredSubscriptionCredentials else {
            notificationLogger.info("Lifecycle: APNs token cached without subscription sync; notifications disabled and no stored credentials")
            return
        }
        Task {
            await syncSubscriptionForCurrentState(forceRegister: false)
        }
    }

    func syncLocationUpdate() async {
        guard enabled || hasStoredSubscriptionCredentials else {
            notificationLogger.info("Lifecycle: location sync skipped; notifications disabled")
            return
        }
        notificationLogger.info("Lifecycle: location changed; syncing subscription")
        await syncSubscriptionForCurrentState(forceRegister: false)
    }

    enum NotificationPlaceChoice: Equatable {
        case city(Int)
        case currentLocation
    }

    nonisolated static func resolveNotificationPlace(
        stored: CLLocationCoordinate2D?,
        cities: [CLLocationCoordinate2D],
        gpsAuthorized: Bool,
        selectedIndex: Int?
    ) -> NotificationPlaceChoice? {
        if let stored, let index = cities.firstIndex(where: { $0.latitude == stored.latitude && $0.longitude == stored.longitude }) {
            return .city(index)
        }
        if gpsAuthorized { return .currentLocation }
        return selectedIndex.map { .city($0) }
    }

    private var resolvedNotificationPlace: NotificationPlaceChoice? {
        let cities = CityService.shared.cities
        return Self.resolveNotificationPlace(
            stored: notificationPlace,
            cities: cities.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) },
            gpsAuthorized: locationService.gpsAuthorized,
            selectedIndex: cities.firstIndex { $0.selected }
        )
    }

    var notificationCity: City? {
        guard case .city(let index) = resolvedNotificationPlace else { return nil }
        return CityService.shared.cities[index]
    }

    var notificationPlaceID: String {
        notificationCity.map {
            WidgetCity.makeID(latitude: $0.lat, longitude: $0.lon, name: $0.label ?? "")
        } ?? WidgetCity.currentLocationID
    }

    func isNotificationPlace(_ city: City?) -> Bool {
        guard enabled, let place = resolvedNotificationPlace else { return false }
        switch place {
        case .currentLocation: return city == nil
        case .city(let index): return city?.objectID == CityService.shared.cities[index].objectID
        }
    }

    func setNotificationPlace(_ city: City?) {
        storeNotificationPlace(city)
        Task { await syncLocationUpdate() }
    }

    func resolveNotificationLocation() async -> (coordinates: CLLocationCoordinate2D, name: String)? {
        let cities = CityService.shared.cities
        if let stored = notificationPlace, !cities.contains(where: { $0.lat == stored.latitude && $0.lon == stored.longitude }) {
            storeNotificationPlace(nil)
        }
        switch resolvedNotificationPlace {
        case .city(let index):
            let city = cities[index]
            if notificationPlace == nil { storeNotificationPlace(city) }
            return (CLLocationCoordinate2D(latitude: city.lat, longitude: city.lon), city.label ?? "")
        case .currentLocation:
            guard let coordinates = await locationService.awaitGPSCoordinates(timeout: .seconds(10)) else { return nil }
            return (coordinates, await locationService.getGPSPlacemarkInfo().name)
        case nil:
            return nil
        }
    }

    private func storeNotificationPlace(_ city: City?) {
        let defaults = UserDefaults.standard
        if let city {
            notificationPlace = CLLocationCoordinate2D(latitude: city.lat, longitude: city.lon)
            defaults.set(city.lat, forKey: notificationPlaceLatitudeKey)
            defaults.set(city.lon, forKey: notificationPlaceLongitudeKey)
        } else {
            notificationPlace = nil
            defaults.removeObject(forKey: notificationPlaceLatitudeKey)
            defaults.removeObject(forKey: notificationPlaceLongitudeKey)
        }
    }

    func reloadNotificationStatus() async {
        notificationLogger.info("Lifecycle: reloadNotificationStatus requested")
        await refreshAuthorizationStatus()
    }

    func requestPermissionOnly() async {
        _ = await requestNotificationPermission()
        await refreshAuthorizationStatus()
    }

    #if DEBUG
    func stageForScreenshots() {
        rainAlertsEnabled = true
        weatherAlertsEnabled = true
        liveRainStatusEnabled = true
        enabled = true
        authorizationStatus = .authorized
    }
    #endif

    private var hasNotificationAuthorization: Bool {
        authorizationStatus == .authorized || authorizationStatus == .provisional || authorizationStatus == .ephemeral
    }

    var hasStoredSubscriptionCredentials: Bool {
        keychain.load(key: subscriptionKey) != nil && keychain.load(key: apiKeyKey) != nil
    }

    private func setRainAlertsEnabledLocally(_ enabled: Bool) {
        rainAlertsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: rainAlertsEnabledKey)
    }

    private func setWeatherAlertsEnabledLocally(_ enabled: Bool) {
        weatherAlertsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: weatherAlertsEnabledKey)
    }

    func setLiveRainStatusEnabledLocally(_ enabled: Bool) {
        liveRainStatusEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: liveRainStatusEnabledKey)
    }

    private func refreshEnabledState() {
        enabled = rainAlertsEnabled || weatherAlertsEnabled || liveRainStatusEnabled
    }

    func notificationSettingsPayload() -> [String: any Sendable] {
        var payload: [String: any Sendable] = [
            "rainAlertsEnabled": rainAlertsEnabled,
            "weatherAlertsEnabled": weatherAlertsEnabled,
            "liveActivityEnabled": liveRainStatusEnabled,
        ]
        if liveRainStatusEnabled, !rainAlertsEnabled {
            payload["liveActivityStandalone"] = true
        }
        return payload
    }

    private func requestNotificationPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            notificationLogger.info("Lifecycle: requestAuthorization started")
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error {
                    notificationLogger.error("Lifecycle: requestAuthorization failed; error=\(error.localizedDescription, privacy: .public)")
                } else {
                    notificationLogger.info("Lifecycle: requestAuthorization completed; granted=\(granted, privacy: .public)")
                }
                continuation.resume(returning: granted)
            }
        }
    }

    private func ensureNotificationAuthorization() async -> Bool {
        let granted = hasNotificationAuthorization ? true : await requestNotificationPermission()
        await refreshAuthorizationStatus()
        return granted || hasNotificationAuthorization
    }

    private func refreshAuthorizationStatus() async {
        #if DEBUG
        if ScreenshotMode.active { return }
        #endif
        let updatedStatus = await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
        authorizationStatus = updatedStatus
        notificationLogger.info("Lifecycle: authorization status refreshed -> \(updatedStatus.debugName, privacy: .public)")
    }

    func syncSubscriptionForCurrentState(forceRegister: Bool) async {
        if let subscriptionSyncTask {
            pendingSyncRequested = true
            pendingSyncForceRegister = pendingSyncForceRegister || forceRegister
            await subscriptionSyncTask.value
            return
        }

        let task = Task { @MainActor [self] in
            var force = forceRegister
            repeat {
                pendingSyncRequested = false
                await performSubscriptionSync(forceRegister: force)
                force = pendingSyncForceRegister
                pendingSyncForceRegister = false
            } while pendingSyncRequested
            subscriptionSyncTask = nil
        }
        subscriptionSyncTask = task
        await task.value
    }
}
