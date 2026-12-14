import Foundation

extension Notification.Name {
    static let weatherRefreshNeeded = Notification.Name("WeatherRefreshNeeded")
    static let watchSettingsDidChange = Notification.Name("WatchSettingsDidChange")
    static let cityToggle = Notification.Name("CityToggle")
    static let forecastModelFallback = Notification.Name("ForecastModelFallback")
    static let mapCenterOnUser = Notification.Name("MapCenterOnUser")
    static let mapCenterOnPlace = Notification.Name("MapCenterOnPlace")
}
