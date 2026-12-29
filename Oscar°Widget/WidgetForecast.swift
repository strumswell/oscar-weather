// The shared forecast and radar requests behind every widget and control, cached per place.
import CoreLocation
import Foundation

enum WidgetForecast {
    typealias Payload = Operations.getForecast.Output.Ok.Body.jsonPayload
    typealias AirPayload = Operations.getAirQuality.Output.Ok.Body.jsonPayload
    typealias Fetched = (value: Payload, fetchedAt: Date)

    private static let hourly: [Operations.getForecast.Input.Query.hourlyPayloadPayload] = [
        .temperature_2m, .weathercode, .is_day, .cloudcover, .cloudcover_low, .cloudcover_mid, .cloudcover_high,
        .relativehumidity_2m, .precipitation, .precipitation_probability, .snowfall,
        .windspeed_10m, .winddirection_10m, .windgusts_10m,
    ]

    @MainActor private static var running: [String: Task<Fetched, any Error>] = [:]

    @MainActor
    static func forecast(_ coordinates: CLLocationCoordinate2D) async throws -> Fetched {
        let cacheKey = key(coordinates)
        if let task = running[cacheKey] { return try await task.value }
        let task = Task {
            defer { running[cacheKey] = nil }
            return try await load(coordinates, cacheKey)
        }
        running[cacheKey] = task
        return try await task.value
    }

    private static func load(_ coordinates: CLLocationCoordinate2D, _ cacheKey: String) async throws -> Fetched {
        let fetched = try await WidgetCache.fetch(cacheKey, maxAge: 55 * 60) {
            let forecast = try await APIClient.shared.getForecast(
                coordinates: coordinates, forecastDays: ._14, hourly: hourly, includesCurrent: false)
            guard forecast.isFresh else { throw URLError(.resourceUnavailable) }
            return forecast
        }
        guard fetched.value.synced(to: WidgetClock.now()).current != nil else { throw URLError(.resourceUnavailable) }
        return fetched
    }

    static func seed(_ forecast: Payload, _ coordinates: CLLocationCoordinate2D) {
        WidgetCache.store(forecast, key(coordinates))
    }

    private static func key(_ coordinates: CLLocationCoordinate2D) -> String {
        WidgetCache.key("forecast2_" + SettingService.resolvedForecastModelPreference.apiValue, coordinates)
    }

    static func air(_ coordinates: CLLocationCoordinate2D) async throws -> AirPayload {
        let cacheKey = WidgetCache.key("air2", coordinates)
        let cached: AirPayload? = WidgetCache.cached(cacheKey)
        let maxAge: TimeInterval = cached.map(startsToday) == true ? 6 * 3600 : 0
        let air = try await WidgetCache.fetch(cacheKey, maxAge: maxAge) {
            try await APIClient.shared.getAirQuality(coordinates: coordinates)
        }.value
        guard startsToday(air) else { throw URLError(.resourceUnavailable) }
        return air
    }

    private static func startsToday(_ air: AirPayload) -> Bool {
        guard let first = air.hourly?.time?.first else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: air.utc_offset_seconds ?? 0) ?? .current
        return calendar.isDate(Date(timeIntervalSince1970: first + 3600), inSameDayAs: DeviceClock.now)
    }

    static func radar(_ coordinates: CLLocationCoordinate2D) async throws -> PrecipSeriesResponse? {
        try await WidgetCache.fetch(WidgetCache.key("radar", coordinates), maxAge: 120, maxStale: 20 * 60) {
            try await APIClient.shared.getRadarSeries(coordinates: coordinates)
        }.value
    }

    static func cachedTimeZone(_ coordinates: CLLocationCoordinate2D) -> TimeZone {
        let cached: Payload? = WidgetCache.cached(key(coordinates))
        return cached?.locationTimeZone ?? .current
    }
}
