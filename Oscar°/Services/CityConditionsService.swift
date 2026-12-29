// Batch current conditions for all saved places in one Open-Meteo request.

import CoreLocation
import Foundation
import HTTPTypes
import SwiftUI

struct CityConditions {
    let temperature: Double
    let weathercode: Int
    let isDay: Bool
    let snapshot: AtmosphereSnapshot

    var conditionText: String {
        WeatherConditionLabel.text(for: weathercode)
    }

    var iconAssetName: String {
        HourlyFormatting.weatherIconName(weatherCode: Double(weathercode), isDay: isDay ? 1 : 0)
    }
}

struct HeldCity {
    let entry: BatchEntry
    let coordinate: CLLocationCoordinate2D
    let fetchedAt: Date

    func isRecent(at now: Date = .now) -> Bool {
        (0..<30 * 60).contains(now.timeIntervalSince(fetchedAt))
    }

    func isShowable(at now: Date = .now) -> Bool {
        (0..<2 * 3600).contains(now.timeIntervalSince(fetchedAt))
    }
}

@MainActor
@Observable
final class CityConditionsStore {
    static let shared = CityConditionsStore()

    private(set) var conditions: [String: CityConditions] = [:]
    @ObservationIgnored private var held: [String: HeldCity] = [:]
    @ObservationIgnored private var radars: [String: (series: PrecipSeriesResponse?, fetchedAt: Date)] = [:]
    @ObservationIgnored private var running: Task<Void, Never>?

    func conditions(for coordinate: CLLocationCoordinate2D) -> CityConditions? {
        conditions[Self.key(for: coordinate)]
    }

    func refresh(coordinates: [CLLocationCoordinate2D]) async {
        let previous = running
        let task = Task {
            await previous?.value
            await load(coordinates.map(LocationService.outboundCoordinate))
        }
        running = task
        await task.value
    }

    private func load(_ coordinates: [CLLocationCoordinate2D]) async {
        let keys = Set(coordinates.map(Self.key(for:)))
        held = held.filter { keys.contains($0.key) || $0.value.isRecent() }
        recalculate()

        let outdated = coordinates.filter { held[Self.key(for: $0)]?.isRecent() != true }
        let withoutRadar = coordinates.filter { !hasRadar(for: $0, within: 5 * 60) }
        async let radarTask = Self.fetchRadar(coordinates: withoutRadar)
        let entries = (try? await Self.fetchBatch(coordinates: outdated)) ?? []
        for (coordinate, entry) in zip(outdated, entries) {
            held[Self.key(for: coordinate)] = HeldCity(entry: entry, coordinate: coordinate, fetchedAt: .now)
        }
        let radarByKey = await radarTask
        for key in withoutRadar.map(Self.key(for:)) {
            radars[key] = (radarByKey[key], .now)
        }
        recalculate()
    }

    private func hasRadar(for coordinate: CLLocationCoordinate2D, within limit: TimeInterval) -> Bool {
        guard let radar = radars[Self.key(for: coordinate)] else { return false }
        return (0..<limit).contains(Date.now.timeIntervalSince(radar.fetchedAt))
    }

    private func recalculate() {
        var updated: [String: CityConditions] = [:]
        for (key, city) in held where city.isShowable() {
            updated[key] = Self.makeConditions(
                entry: city.entry,
                coordinate: city.coordinate,
                radar: hasRadar(for: city.coordinate, within: 20 * 60) ? radars[key]?.series : nil,
                at: .now
            )
        }
        conditions = updated
        radars = radars.filter { held[$0.key] != nil }
    }

    private static func fetchRadar(
        coordinates: [CLLocationCoordinate2D]
    ) async -> [String: PrecipSeriesResponse] {
        await withTaskGroup(of: (String, PrecipSeriesResponse?).self) { group in
            for coordinate in coordinates {
                group.addTask {
                    let series = try? await APIClient.shared.getRadarSeries(coordinates: coordinate)
                    return (Self.key(for: coordinate), series ?? nil)
                }
            }
            var result: [String: PrecipSeriesResponse] = [:]
            for await (key, series) in group {
                if let series {
                    result[key] = series
                }
            }
            return result
        }
    }

    nonisolated private static func key(for coordinate: CLLocationCoordinate2D) -> String {
        let rounded = LocationService.outboundCoordinate(coordinate)
        return "\(rounded.latitude),\(rounded.longitude)"
    }

    static func makeConditions(
        entry: BatchEntry,
        coordinate: CLLocationCoordinate2D,
        radar: PrecipSeriesResponse?,
        at date: Date,
        clockOffset: TimeInterval = DeviceClock.offset
    ) -> CityConditions? {
        let time = date.timeIntervalSince1970 + clockOffset
        guard let slots = entry.minutely_15,
              let index = slots.time.lastIndex(where: { $0 <= time }),
              time - slots.time[index] < 900
        else { return nil }

        func value(_ values: [Double?]?) -> Double? { values?[safe: index] ?? nil }

        guard let temperature = value(slots.temperature), let weathercode = value(slots.weathercode) else { return nil }
        let isDay = value(slots.is_day)

        let shell = Weather()
        shell.precipSeries = radar
        shell.forecast = .init(
            latitude: entry.latitude,
            longitude: entry.longitude,
            utc_offset_seconds: entry.utc_offset_seconds,
            hourly: .init(
                time: [slots.time[index]],
                relativehumidity_2m: value(slots.relativehumidity_2m).map { [$0] },
                pressure_msl: value(slots.pressure_msl).map { [$0] }
            ),
            current: .init(
                cloudcover: value(slots.cloudcover) ?? 0,
                time: slots.time[index],
                temperature: temperature,
                windspeed: value(slots.windspeed) ?? 0,
                wind_direction_10m: value(slots.wind_direction_10m) ?? 0,
                weathercode: weathercode,
                precipitation: value(slots.precipitation),
                is_day: isDay
            )
        )

        return CityConditions(
            temperature: temperature,
            weathercode: WeatherConditionLabel.code(Int(weathercode), radar: radar),
            isDay: isDay == 1,
            snapshot: AtmosphereWeatherMapper.snapshot(from: shell, at: coordinate)
        )
    }

    static func fetchBatch(coordinates: [CLLocationCoordinate2D]) async throws -> [BatchEntry] {
        guard !coordinates.isEmpty else { return [] }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: coordinates.map { String($0.latitude) }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: coordinates.map { String($0.longitude) }.joined(separator: ",")),
            URLQueryItem(
                name: "minutely_15",
                value: "temperature,weathercode,cloudcover,windspeed,wind_direction_10m,precipitation,is_day,"
                    + "relativehumidity_2m,pressure_msl"
            ),
            URLQueryItem(name: "forecast_minutely_15", value: "192"),
            URLQueryItem(name: "past_minutely_15", value: "2"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.addAPIContactIdentity()
        let sentAt = Date.now
        let (data, http) = try await APIClient.fetchWithRetry(request)
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        if let date = http.value(forHTTPHeaderField: "Date"),
           let offset = DeviceClock.measuredOffset(from: [.date: date], sentAt: sentAt) {
            DeviceClock.offset = offset
        }
        return try decodeBatch(data, count: coordinates.count)
    }

    static func decodeBatch(_ data: Data, count: Int) throws -> [BatchEntry] {
        let decoder = JSONDecoder()
        let entries = try (try? decoder.decode([BatchEntry].self, from: data))
            ?? [decoder.decode(BatchEntry.self, from: data)]
        guard entries.count == count else { throw URLError(.cannotParseResponse) }
        return entries
    }
}

struct BatchEntry: Codable, Sendable {
    struct Slots: Codable, Sendable {
        var time: [Double]
        var temperature: [Double?]?
        var weathercode: [Double?]?
        var cloudcover: [Double?]?
        var windspeed: [Double?]?
        var wind_direction_10m: [Double?]?
        var precipitation: [Double?]?
        var is_day: [Double?]?
        var relativehumidity_2m: [Double?]?
        var pressure_msl: [Double?]?
    }

    let latitude: Double
    let longitude: Double
    let utc_offset_seconds: Int?
    var minutely_15: Slots?
}
