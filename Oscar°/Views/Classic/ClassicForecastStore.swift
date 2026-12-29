// One forecast per place for the classic (iOS 6) theme's card deck.

import CoreLocation
import Foundation
import Observation

struct ClassicPlace: Identifiable, Hashable {
    let id: String
    let title: String
    let coordinate: CLLocationCoordinate2D
    let isCurrentLocation: Bool

    static func == (lhs: ClassicPlace, rhs: ClassicPlace) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    @MainActor
    func displayTitle(locationName: String) -> String {
        guard isCurrentLocation, CityService.shared.getSelectedCity() == nil, !locationName.isEmpty else {
            return title
        }
        return locationName
    }
}

struct ClassicForecast {
    typealias Payload = Operations.getForecast.Output.Ok.Body.jsonPayload

    let payload: Payload
    let sky: AtmosphereSnapshot
    let currentWeatherCode: Double
    let updatedAt: Date
}

struct ClassicHeldForecast {
    let payload: ClassicForecast.Payload
    let fetchedAt: Date
    let coordinate: CLLocationCoordinate2D
    let model: ForecastModelPreference
    var radar: PrecipSeriesResponse?

    func isNear(_ other: CLLocationCoordinate2D) -> Bool {
        CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude)) < 1_000
    }

    func isReusable(at place: CLLocationCoordinate2D, model: ForecastModelPreference, now: Date = .now) -> Bool {
        isNear(place)
            && self.model == model
            && (0..<30 * 60).contains(now.timeIntervalSince(fetchedAt))
            && payload.dayIndex(at: now.addingTimeInterval(DeviceClock.offset)) == 0
    }
}

@MainActor
@Observable
final class ClassicForecastStore {
    static let shared = ClassicForecastStore()

    private(set) var places: [ClassicPlace] = []
    private(set) var forecasts: [ClassicPlace.ID: ClassicForecast] = [:]
    @ObservationIgnored private var held: [ClassicPlace.ID: ClassicHeldForecast] = [:]
    @ObservationIgnored private var running: Task<Void, Never>?

    private init() {}

    func refresh(onlyMissing: Bool = false, limit: Int = .max) async {
        updatePlaces()
        recalculate()
        let previous = running
        let task = Task {
            await previous?.value
            await load(onlyMissing: onlyMissing, limit: limit)
        }
        running = task
        await task.value
    }

    private func updatePlaces() {
        var next: [ClassicPlace] = []
        if let gps = LocationService.shared.getGPSCoordinates() {
            next.append(ClassicPlace(
                id: "current-location",
                title: CityService.shared.currentLocationDisplayName,
                coordinate: gps,
                isCurrentLocation: true
            ))
        }
        for city in CityService.shared.cities {
            next.append(ClassicPlace(
                id: city.objectID.uriRepresentation().absoluteString,
                title: city.displayName,
                coordinate: CLLocationCoordinate2D(latitude: city.lat, longitude: city.lon),
                isCurrentLocation: false
            ))
        }
        places = next
    }

    private func load(onlyMissing: Bool, limit: Int) async {
        let model = SettingService.shared.forecastModelPreference
        let results = await withTaskGroup(of: (ClassicPlace, Payload?, PrecipSeriesResponse?).self) { group in
            for place in places.prefix(limit) where !onlyMissing || forecasts[place.id] == nil {
                let needsForecast = held[place.id]?.isReusable(at: place.coordinate, model: model) != true
                group.addTask {
                    async let radar = try? APIClient.shared.getRadarSeries(coordinates: place.coordinate)
                    var payload: Payload?
                    if needsForecast {
                        payload = try? await APIClient.shared.getForecast(coordinates: place.coordinate)
                    }
                    return (place, payload, await radar)
                }
            }
            var results: [(ClassicPlace, Payload?, PrecipSeriesResponse?)] = []
            for await result in group { results.append(result) }
            return results
        }
        for (place, payload, radar) in results {
            if let payload {
                let dataTime = (payload.dataTime ?? .distantPast).addingTimeInterval(-DeviceClock.offset)
                held[place.id] = ClassicHeldForecast(
                    payload: payload,
                    fetchedAt: dataTime > .now.addingTimeInterval(-900) ? .now : dataTime,
                    coordinate: place.coordinate,
                    model: model
                )
            }
            held[place.id]?.radar = radar
        }
        recalculate()
    }

    private func recalculate() {
        var updated: [ClassicPlace.ID: ClassicForecast] = [:]
        for place in places {
            guard let forecast = held[place.id], forecast.isNear(place.coordinate) else { continue }
            let payload = forecast.payload.synced(to: .now)
            guard let current = payload.current else { continue }
            updated[place.id] = ClassicForecast(
                payload: payload,
                sky: Self.sky(for: payload, radar: forecast.radar, at: place.coordinate),
                currentWeatherCode: Double(WeatherConditionLabel.code(Int(current.weathercode), radar: forecast.radar)),
                updatedAt: forecast.fetchedAt
            )
        }
        forecasts = updated
        held = held.filter { updated[$0.key] != nil }
    }

    private typealias Payload = ClassicForecast.Payload

    private static func sky(
        for payload: Payload,
        radar: PrecipSeriesResponse?,
        at coordinate: CLLocationCoordinate2D
    ) -> AtmosphereSnapshot {
        let shell = Weather()
        shell.forecast = payload
        shell.precipSeries = radar
        return AtmosphereWeatherMapper.snapshot(from: shell, at: coordinate)
    }
}
