//
//  ClassicForecastStore.swift
//  Oscar°
//
//  Forecasts for every place the classic (iOS 6) theme pages through. The
//  modern app keeps one live `Weather` for the selected place; the classic
//  deck shows all places at once, so it fetches one forecast per place
//  through the same generated client (units, model preference and URL cache
//  come along for free).
//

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
}

struct ClassicForecast {
    typealias Payload = Operations.getForecast.Output.Ok.Body.jsonPayload

    let payload: Payload
    let sky: AtmosphereSnapshot
    let currentWeatherCode: Double
}

@MainActor
@Observable
final class ClassicForecastStore {
    static let shared = ClassicForecastStore()

    private(set) var places: [ClassicPlace] = []
    private(set) var forecasts: [ClassicPlace.ID: ClassicForecast] = [:]
    private(set) var updatedAt: Date?

    private init() {}

    func refresh(onlyMissing: Bool = false) async {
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

        let payloads = await withTaskGroup(of: (ClassicPlace.ID, Payload?, PrecipSeriesResponse?).self) { group in
            for place in next where !onlyMissing || forecasts[place.id] == nil {
                group.addTask {
                    async let radar = try? APIClient.shared.getRadarSeries(coordinates: place.coordinate)
                    let payload = try? await APIClient.shared.getForecast(coordinates: place.coordinate)
                    return (place.id, payload, await radar)
                }
            }
            var result: [ClassicPlace.ID: (Payload, PrecipSeriesResponse?)] = [:]
            for await (id, payload, radar) in group {
                if let payload { result[id] = (payload, radar) }
            }
            return result
        }
        var fetched: [ClassicPlace.ID: ClassicForecast] = [:]
        for place in next {
            guard let (payload, radar) = payloads[place.id] else { continue }
            fetched[place.id] = ClassicForecast(
                payload: payload,
                sky: Self.sky(for: payload, radar: radar, at: place.coordinate),
                currentWeatherCode: Double(WeatherConditionLabel.code(Int(payload.current?.weathercode ?? 0), radar: radar))
            )
        }

        forecasts = forecasts.filter { entry in next.contains { $0.id == entry.key } }
        forecasts.merge(fetched) { _, new in new }
        if !fetched.isEmpty { updatedAt = .now }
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
