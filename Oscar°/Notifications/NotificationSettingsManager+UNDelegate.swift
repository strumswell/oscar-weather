import UserNotifications

extension NotificationSettingsManager: @preconcurrency UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let request = notification.request
        notificationLogger.info("Lifecycle: willPresent notification; identifier=\(request.identifier, privacy: .public) trigger=\(String(describing: request.trigger), privacy: .public)")
        UsageStatsStore.shared.record { $0.notificationsShown += 1 }
        return UNNotificationPresentationOptions(arrayLiteral: .banner, .sound)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let request = response.notification.request
        notificationLogger.info("Lifecycle: didReceive notification response; identifier=\(request.identifier, privacy: .public) actionIdentifier=\(response.actionIdentifier, privacy: .public)")
        UsageStatsStore.shared.record { $0.notificationsOpened += 1 }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let place = notificationCity.map {
            WidgetCity.makeID(latitude: $0.lat, longitude: $0.lon, name: $0.label ?? "")
        } ?? WidgetCity.currentLocationID
        switch request.content.userInfo["type"] as? String {
        case "rain_start", "rain_continuing", "rain_end": openedLink = .oscarRadar(place)
        case "weather_alert": openedLink = .oscarAlerts(place)
        case "weather_alert_clear": openedLink = .oscarPlace(place)
        default: break
        }
    }
}

extension UNAuthorizationStatus {
    var debugName: String {
        switch self {
        case .notDetermined:
            "notDetermined"
        case .denied:
            "denied"
        case .authorized:
            "authorized"
        case .provisional:
            "provisional"
        case .ephemeral:
            "ephemeral"
        @unknown default:
            "unknown"
        }
    }
}
